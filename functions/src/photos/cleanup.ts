/**
 * Storage cleanup for record photos (Phase 3 / C37).
 *
 * Two complementary paths keep the photo bucket tidy without
 * trusting the client to do its own bookkeeping:
 *
 * 1. **Reactive: `recordDeleted`** — Firestore `onDocumentDeleted`
 *    trigger on `/users/{uid}/records/{recordID}`. Lists every
 *    blob under the record's Storage prefix and deletes them.
 *
 *    We deliberately **do not** parse `photoURLs` from the deleted
 *    document. Listing the prefix instead picks up:
 *    - photos that uploaded successfully but never made it into
 *      the record (eg. a `submit()` that crashed between upload
 *      and the Firestore write);
 *    - inconsistent state from any earlier client bug;
 *    - photos uploaded by future code paths that the deleted
 *      doc's schema never mentioned.
 *
 * 2. **Periodic: `storagePhotoOrphanReaper`** — daily cron at
 *    03:00 UTC. Walks the entire `users/` prefix in Storage,
 *    groups blobs by `(uid, recordID)`, and for each pair checks
 *    whether the parent Firestore doc exists. Missing → orphan
 *    → delete. Compensates for:
 *    - submit-rollback paths whose `delete(url:)` itself failed
 *      and got swallowed by the client;
 *    - account-deletion paths that don't iterate records;
 *    - manual data corrections / migrations done in the console.
 *
 * Pure-core / thin-trigger pattern
 * --------------------------------
 *
 * Both functions split orchestration (`runRecordDeleted`,
 * `runOrphanReaper`) from the trigger wrappers. Tests inject
 * stub `listFiles` / `deleteFile` / `recordExists` deps; the
 * triggers inject `firebase-admin` SDK calls — keeps unit tests
 * fast and deterministic.
 */

import { logger } from "firebase-functions";
import { onDocumentDeleted } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";

// MARK: - Pure deps

/**
 * Minimal Storage seam used by `runRecordDeleted`. The reaper
 * extends it with `recordExists`. We keep the surfaces small so
 * tests don't have to mimic the full `firebase-admin` Storage
 * client.
 */
export interface CleanupDeps {
  /** Returns Storage paths under the given prefix. */
  readonly listFiles: (prefix: string) => Promise<readonly string[]>;
  /** Deletes a single Storage path. */
  readonly deleteFile: (path: string) => Promise<void>;
}

export interface ReaperDeps extends CleanupDeps {
  /**
   * Returns `true` when `/users/{uid}/records/{recordID}` exists
   * in Firestore. Used to decide whether a Storage prefix is
   * orphaned.
   */
  readonly recordExists: (uid: string, recordID: string) => Promise<boolean>;
}

// MARK: - Path layout

/**
 * Canonical Storage layout for record photos. Mirrors the iOS
 * client's `LiveStoragePhotoUploadService.path(...)`. Centralised
 * here so the reactive trigger and the reaper agree on shape.
 */
export const RECORD_PHOTO_PREFIX = "users/";

/**
 * Matches `users/{uid}/records/{recordID}/{anything}`. Capture
 * groups: `[1]` uid, `[2]` recordID. The reaper uses this to
 * group blobs by their parent record before talking to Firestore.
 */
export const RECORD_PHOTO_PATH_REGEX = /^users\/([^/]+)\/records\/([^/]+)\//;

function recordPrefix(uid: string, recordID: string): string {
  return `users/${uid}/records/${recordID}/`;
}

// MARK: - Reactive: runRecordDeleted

export interface RecordDeletedResult {
  readonly deletedCount: number;
  readonly attempted: number;
}

/**
 * Deletes every blob under `users/{uid}/records/{recordID}/`.
 *
 * - Idempotent: no blobs → returns `{deletedCount: 0, attempted: 0}`.
 * - Resilient: a failure on one blob is logged and the loop
 *   continues with the rest. The reaper will sweep up later.
 */
export async function runRecordDeleted(
  uid: string,
  recordID: string,
  deps: CleanupDeps,
): Promise<RecordDeletedResult> {
  const prefix = recordPrefix(uid, recordID);
  const paths = await deps.listFiles(prefix);

  let deletedCount = 0;
  for (const path of paths) {
    try {
      await deps.deleteFile(path);
      deletedCount += 1;
    } catch (error) {
      logger.error("recordDeleted: failed to delete blob", {
        uid,
        recordID,
        path,
        error: error instanceof Error ? error.message : String(error),
      });
    }
  }
  return { deletedCount, attempted: paths.length };
}

// MARK: - Periodic: runOrphanReaper

export interface OrphanReaperResult {
  /** Distinct `(uid, recordID)` pairs we considered. */
  readonly recordsScanned: number;
  /** Pairs whose Firestore parent doc was missing. */
  readonly orphansFound: number;
  /** Blobs successfully deleted. */
  readonly blobsDeleted: number;
}

/**
 * Walks the `users/` prefix, groups blobs by `(uid, recordID)`,
 * and deletes those whose Firestore parent doc no longer exists.
 *
 * Cost-shape note
 * ---------------
 *
 * The function performs one Firestore `get` per distinct record
 * id encountered. Even at 100k records that's ~100k reads / day,
 * which is well inside the free tier and trivially cheap. We do
 * **not** parallelise the existence checks: serial keeps memory
 * flat and avoids accidentally tripping per-second quotas during
 * bursts.
 */
export async function runOrphanReaper(
  deps: ReaperDeps,
): Promise<OrphanReaperResult> {
  const allPaths = await deps.listFiles(RECORD_PHOTO_PREFIX);

  // Group by `(uid, recordID)`. Each record can have up to
  // `Record.maxPhotoCount` blobs (10 in C36); we delete them as
  // a batch when the record is missing.
  const grouped = new Map<string, { uid: string; recordID: string; paths: string[] }>();
  for (const path of allPaths) {
    const match = path.match(RECORD_PHOTO_PATH_REGEX);
    if (!match) continue;
    const uid = match[1];
    const recordID = match[2];
    if (uid === undefined || recordID === undefined) continue;
    const key = `${uid}|${recordID}`;
    let entry = grouped.get(key);
    if (entry === undefined) {
      entry = { uid, recordID, paths: [] };
      grouped.set(key, entry);
    }
    entry.paths.push(path);
  }

  let orphansFound = 0;
  let blobsDeleted = 0;
  for (const { uid, recordID, paths } of grouped.values()) {
    const exists = await deps.recordExists(uid, recordID);
    if (exists) continue;
    orphansFound += 1;
    for (const path of paths) {
      try {
        await deps.deleteFile(path);
        blobsDeleted += 1;
      } catch (error) {
        // Logging the path keeps forensics workable when the
        // bucket has thousands of orphans and only a sliver fail.
        logger.error("orphanReaper: failed to delete orphan blob", {
          uid,
          recordID,
          path,
          error: error instanceof Error ? error.message : String(error),
        });
      }
    }
  }

  return {
    recordsScanned: grouped.size,
    orphansFound,
    blobsDeleted,
  };
}

// MARK: - Triggers

/**
 * Firestore-trigger wrapper around `runRecordDeleted`. The handler
 * unpacks the path params, builds Storage-backed deps, and logs
 * a structured summary for Cloud Logging.
 */
export const recordDeleted = onDocumentDeleted(
  {
    document: "users/{uid}/records/{recordID}",
    // Must match the Firestore database location — v2 Firestore
    // triggers are refused at deploy time when the function region
    // and the database region differ.
    region: "europe-west1",
  },
  async (event) => {
    const uid = event.params["uid"];
    const recordID = event.params["recordID"];
    if (typeof uid !== "string" || typeof recordID !== "string") {
      logger.error("recordDeleted: missing path params", {
        params: event.params,
      });
      return;
    }

    const bucket = getStorage().bucket();
    const result = await runRecordDeleted(uid, recordID, {
      listFiles: async (prefix) => {
        const [files] = await bucket.getFiles({ prefix });
        return files.map((f) => f.name);
      },
      deleteFile: async (path) => {
        await bucket.file(path).delete();
      },
    });

    logger.info("recordDeleted: cleanup complete", {
      uid,
      recordID,
      ...result,
    });
  },
);

/**
 * Daily reaper. We pin 03:00 UTC because it's well outside both
 * European and US peak hours — a reaper that lists thousands of
 * blobs and burns Firestore read quota shouldn't compete with
 * real users for resources.
 *
 * `retryCount: 0` because the reaper is idempotent and runs every
 * day anyway: a one-off failure is cheaper to skip than to retry
 * (retries would double the daily list-bucket cost).
 */
export const storagePhotoOrphanReaper = onSchedule(
  {
    schedule: "0 3 * * *",
    timeZone: "UTC",
    // List + per-record-existence checks scale with the bucket
    // size; budget 9 min so the function survives a launch-week
    // spike before we revisit. Cloud Functions v2 caps timeout at
    // 60 min, so there's plenty of headroom to bump later.
    timeoutSeconds: 540,
    memory: "512MiB",
    retryCount: 0,
    // Co-located with Firestore and the default Storage bucket, both
    // in europe-west1 — the reaper lists the whole bucket nightly,
    // so a cross-region deployment would pay egress on every scan.
    region: "europe-west1",
  },
  async () => {
    const bucket = getStorage().bucket();
    const firestore = getFirestore();
    const result = await runOrphanReaper({
      listFiles: async (prefix) => {
        const [files] = await bucket.getFiles({ prefix });
        return files.map((f) => f.name);
      },
      deleteFile: async (path) => {
        await bucket.file(path).delete();
      },
      recordExists: async (uid, recordID) => {
        const doc = await firestore.doc(`users/${uid}/records/${recordID}`).get();
        return doc.exists;
      },
    });
    logger.info("orphanReaper: cleanup complete", result);
  },
);
