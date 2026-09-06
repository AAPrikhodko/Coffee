/**
 * Reaper for abandoned guest accounts (Phase 8.5 / C102c).
 *
 * Anonymous sign-in hands every visitor a real Firebase uid, and the
 * app happily stores records under it. Most of those uids are never
 * upgraded and never come back: the app gets deleted, the phone gets
 * wiped, the Keychain entry is lost on a restore, or the user signs
 * out of the guest session — which is a one-way door, since there is
 * no credential to sign back in with.
 *
 * Nothing removes them. They accumulate in Auth forever, each one
 * still carrying whatever records, photos and settings the person
 * logged before walking away. That is personal data retained with no
 * purpose and no way for its owner to reach it, which is precisely
 * what GDPR storage limitation is about, and the project is deployed
 * in `europe-west1`.
 *
 * Why this is separate from `userDeleted`
 * ---------------------------------------
 *
 * `userDeleted` erases a user's data when *something* deletes their
 * Auth record. It has no opinion on when that should happen. This
 * function is the missing half: it decides which guests are gone for
 * good and pulls the trigger.
 *
 * Why it erases the data itself
 * -----------------------------
 *
 * `deleteUser()` does fire the `userDeleted` trigger, and relying on
 * that would make this module a one-liner. We don't, for two reasons.
 * Firebase already ships one API where the trigger silently does not
 * fire — bulk `deleteUsers()` skips it by design — so trigger
 * delivery is a behaviour that has proven to depend on which call you
 * happen to make. And a trigger that fails leaves records whose owner
 * no longer exists: invisible to the client, invisible to the photo
 * reaper, and unreachable by any future sweep, since the uid that
 * would identify them is gone.
 *
 * So the order here is data first, Auth record second, and a user
 * whose data would not erase is left intact for the next run rather
 * than being turned into an orphan. `userDeleted` still fires
 * afterwards and finds nothing left to do; one no-op recursive delete
 * and one empty bucket listing per reaped guest, once a month, is a
 * fair price for not depending on it.
 */

import { logger } from "firebase-functions";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";

import { runUserDeleted } from "./deleteUserData.js";

// MARK: - Tuning

/**
 * How long a guest has to be silent before we consider them gone.
 *
 * Twelve months, expressed as 365 days rather than calendar months
 * because the boundary is a judgement call either way and a fixed
 * span is far easier to reason about at 3am. Long enough to cover a
 * person who tracks coffee only on holiday, and to sit comfortably
 * inside the retention window any reasonable privacy policy states.
 */
export const GUEST_INACTIVITY_MS = 365 * 24 * 60 * 60 * 1000;

/**
 * Ceiling on how many accounts a single run may destroy.
 *
 * This is the most destructive code in the project, and it runs
 * unattended. A bad predicate — a units mix-up, a field that starts
 * coming back null — would otherwise wipe the entire user base on its
 * first misfire. With a cap, the same bug takes out at most this many
 * and shows up in the logs as a suspiciously round number while the
 * rest are still there.
 */
export const MAX_REAPED_PER_RUN = 500;

// MARK: - Pure core

/**
 * The subset of an Auth `UserRecord` the decision actually depends
 * on, so the predicate can be tested without conjuring SDK objects.
 * Timestamps are epoch milliseconds; `null` means the field was
 * absent.
 */
export interface GuestCandidate {
  readonly uid: string;
  /** Length of `UserRecord.providerData`. */
  readonly providerCount: number;
  readonly hasEmail: boolean;
  readonly hasPhoneNumber: boolean;
  readonly createdAtMs: number | null;
  readonly lastSignInAtMs: number | null;
  readonly lastRefreshAtMs: number | null;
}

/**
 * True only for accounts with no way to sign back in.
 *
 * Deliberately over-strict. An anonymous record has empty
 * `providerData` and neither an email nor a phone number, and linking
 * any provider populates all three, so checking one would do. We
 * check all three anyway: the cost is nothing, and the failure mode
 * of a false positive here is deleting a real person's account.
 */
export function isGuest(user: GuestCandidate): boolean {
  return (
    user.providerCount === 0 && !user.hasEmail && !user.hasPhoneNumber
  );
}

/**
 * When the account was last known to be in someone's hands.
 *
 * `lastRefreshTime` is the honest signal: the SDK renews the ID token
 * roughly hourly while the app is open, so it tracks actual use.
 * `lastSignInTime` does not — a guest signs in exactly once, at
 * creation, and the session then persists indefinitely, so an account
 * in daily use would look untouched since the day it was made.
 *
 * The fallbacks exist because both fields have been null in the wild
 * for older records. `null` all the way down means we know nothing
 * about this account, which is treated as "do not touch" below — the
 * two possible mistakes here are not symmetric.
 */
export function lastActiveAtMs(user: GuestCandidate): number | null {
  return user.lastRefreshAtMs ?? user.lastSignInAtMs ?? user.createdAtMs;
}

/** Milliseconds since the account was last known to be in use. */
export function idleMs(user: GuestCandidate, nowMs: number): number | null {
  const last = lastActiveAtMs(user);
  return last === null ? null : nowMs - last;
}

export function shouldReap(
  user: GuestCandidate,
  nowMs: number,
  maxIdleMs: number = GUEST_INACTIVITY_MS,
): boolean {
  if (!isGuest(user)) return false;
  const idle = idleMs(user, nowMs);
  // An account with no usable timestamp survives. Keeping a dead uid
  // costs a row in Auth; deleting a live one costs someone every cup
  // they ever logged.
  return idle !== null && idle >= maxIdleMs;
}

// MARK: - Orchestration

export interface GuestPage {
  readonly users: readonly GuestCandidate[];
  /** Absent on the last page. */
  readonly nextPageToken?: string | undefined;
}

export interface GuestReaperDeps {
  readonly listUsers: (pageToken?: string) => Promise<GuestPage>;
  /** Erases Firestore + Storage for the uid. Must throw on failure. */
  readonly eraseUserData: (uid: string) => Promise<void>;
  /** Deletes the Auth record. Single-user call, so triggers still fire. */
  readonly deleteAuthUser: (uid: string) => Promise<void>;
  readonly now: () => number;
}

export interface GuestReaperOptions {
  readonly maxIdleMs?: number;
  readonly maxReaped?: number;
  /**
   * Logs what would be destroyed and destroys nothing.
   *
   * Worth having for the first production run: the predicate depends
   * on Auth metadata whose shape we can only assume until we have
   * seen it, and "how many accounts does this match?" is a question
   * best answered before the answer is irreversible.
   */
  readonly dryRun?: boolean;
}

export interface GuestReaperResult {
  /** Accounts examined. */
  readonly scanned: number;
  /** Of those, ones with no way to sign back in. */
  readonly guests: number;
  /**
   * Guests whose `lastRefreshTime` was absent, so the decision fell
   * back to sign-in or creation time.
   *
   * Reported because it is the one assumption in this module that
   * unit tests cannot check: if Auth turns out never to populate the
   * field, every guest silently gets judged on their creation date,
   * and a year-old account in daily use would be reaped. A dry run
   * that returns a large number here means stop and rethink, not
   * "remove the flag and let it rip".
   */
  readonly guestsWithoutRefreshTime: number;
  /** Guests idle past the threshold. */
  readonly eligible: number;
  /** Actually destroyed. Always 0 on a dry run. */
  readonly reaped: number;
  /** Skipped because erasing their data failed; retried next month. */
  readonly failed: number;
  /** True when the run stopped early on `maxReaped`. */
  readonly capped: boolean;
  readonly dryRun: boolean;
}

/**
 * Walks every Auth account and destroys the abandoned guests.
 *
 * Failures are per-user and never abort the sweep: one account stuck
 * behind a Firestore hiccup should not keep the other four hundred
 * alive for another month. A user whose data would not erase keeps
 * their Auth record, so the next run finds them again — the opposite
 * choice would leave data that nothing can ever identify as garbage.
 */
export async function runGuestReaper(
  deps: GuestReaperDeps,
  options: GuestReaperOptions = {},
): Promise<GuestReaperResult> {
  const maxIdleMs = options.maxIdleMs ?? GUEST_INACTIVITY_MS;
  const maxReaped = options.maxReaped ?? MAX_REAPED_PER_RUN;
  const dryRun = options.dryRun ?? false;
  const nowMs = deps.now();

  let scanned = 0;
  let guests = 0;
  let guestsWithoutRefreshTime = 0;
  let eligible = 0;
  let reaped = 0;
  let failed = 0;
  let capped = false;

  let pageToken: string | undefined;
  do {
    const page = await deps.listUsers(pageToken);
    for (const user of page.users) {
      scanned += 1;
      if (!isGuest(user)) continue;
      guests += 1;
      if (user.lastRefreshAtMs === null) guestsWithoutRefreshTime += 1;
      if (!shouldReap(user, nowMs, maxIdleMs)) continue;
      eligible += 1;

      if (dryRun) continue;
      if (reaped >= maxReaped) {
        capped = true;
        break;
      }

      try {
        await deps.eraseUserData(user.uid);
        await deps.deleteAuthUser(user.uid);
        reaped += 1;
      } catch (error) {
        failed += 1;
        logger.error("guestReaper: failed to reap guest", {
          uid: user.uid,
          idleDays: Math.floor((idleMs(user, nowMs) ?? 0) / 86_400_000),
          error: error instanceof Error ? error.message : String(error),
        });
      }
    }
    pageToken = capped ? undefined : page.nextPageToken;
  } while (pageToken !== undefined);

  if (capped) {
    logger.warn("guestReaper: hit the per-run ceiling", { maxReaped, eligible });
  }

  return {
    scanned,
    guests,
    guestsWithoutRefreshTime,
    eligible,
    reaped,
    failed,
    capped,
    dryRun,
  };
}

// MARK: - Trigger

/**
 * Monthly, at 04:00 UTC on the 1st.
 *
 * Monthly rather than daily because the input barely moves — a guest
 * crosses the twelve-month line on their own schedule, and a day of
 * latency on a year-old account means nothing — and because a full
 * `listUsers` walk plus a Firestore tree delete per hit is not work
 * worth repeating nightly. The hour keeps it clear of the 03:00 photo
 * reaper so the two never contend for the same bucket.
 *
 * `GUEST_REAPER_DRY_RUN=true` in the function's environment turns the
 * run into a report. Intended for the first deploy; see
 * `docs/cloud-functions.md`.
 */
export const guestAccountReaper = onSchedule(
  {
    schedule: "0 4 1 * *",
    timeZone: "UTC",
    // A full Auth walk plus a recursive Firestore delete per reaped
    // guest. 9 minutes is the same budget the photo reaper runs on,
    // and the per-run ceiling bounds the deletion half regardless.
    timeoutSeconds: 540,
    memory: "512MiB",
    // Idempotent and monthly: a failed run costs at most a month of
    // latency, whereas a retry re-walks every account for nothing.
    retryCount: 0,
    region: "europe-west1",
  },
  async () => {
    const auth = getAuth();
    const firestore = getFirestore();
    const bucket = getStorage().bucket();

    const result = await runGuestReaper(
      {
        now: () => Date.now(),
        listUsers: async (pageToken) => {
          const page = await auth.listUsers(1000, pageToken);
          return {
            users: page.users.map(toCandidate),
            nextPageToken: page.pageToken,
          };
        },
        eraseUserData: async (uid) => {
          await runUserDeleted(uid, {
            deleteFirestoreTree: async (id) => {
              await firestore.recursiveDelete(firestore.doc(`users/${id}`));
            },
            listFiles: async (prefix) => {
              const [files] = await bucket.getFiles({ prefix });
              return files.map((f) => f.name);
            },
            deleteFile: async (path) => {
              await bucket.file(path).delete({ ignoreNotFound: true });
            },
          });
        },
        // One at a time, not `deleteUsers()`: bulk deletion skips the
        // `userDeleted` trigger by design, and while this function no
        // longer depends on that trigger, silently disabling it for a
        // whole class of deletions is not a thing to do by accident.
        deleteAuthUser: async (uid) => {
          await auth.deleteUser(uid);
        },
      },
      { dryRun: process.env["GUEST_REAPER_DRY_RUN"] === "true" },
    );

    logger.info("guestReaper: sweep complete", result);
  },
);

/**
 * Narrows an Auth `UserRecord` to the fields the predicate reads.
 * Metadata timestamps arrive as UTC date strings; anything that does
 * not parse becomes `null` and falls through to the next fallback,
 * rather than turning into `NaN` or an epoch-zero date that would
 * read as two-and-a-half decades of inactivity.
 */
function toCandidate(user: {
  uid: string;
  email?: string | undefined;
  phoneNumber?: string | undefined;
  providerData: readonly unknown[];
  metadata: {
    creationTime: string;
    lastSignInTime: string | null;
    lastRefreshTime?: string | null;
  };
}): GuestCandidate {
  return {
    uid: user.uid,
    providerCount: user.providerData.length,
    hasEmail: (user.email ?? "") !== "",
    hasPhoneNumber: (user.phoneNumber ?? "") !== "",
    createdAtMs: parseTime(user.metadata.creationTime),
    lastSignInAtMs: parseTime(user.metadata.lastSignInTime),
    lastRefreshAtMs: parseTime(user.metadata.lastRefreshTime),
  };
}

function parseTime(value: string | null | undefined): number | null {
  if (value === null || value === undefined || value === "") return null;
  const parsed = Date.parse(value);
  return Number.isNaN(parsed) ? null : parsed;
}
