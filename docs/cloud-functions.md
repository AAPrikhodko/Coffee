# Cloud Functions — operator guide

This document covers the Cloud Functions side of Coffee: how to set
up a dev environment, run the Firebase emulators locally, deploy to
production, and reason about the production layout.

The Swift app does not invoke Cloud Functions directly. They are
event triggers and scheduled workers whose job is to keep server
state consistent with what the client does — deleting the blobs and
documents that a record or an account leaves behind.

---

## TL;DR

```bash
# One-time setup
cd functions
nvm use          # Node 22, per .nvmrc
npm install

# Build + lint locally
npm run build
npm run lint

# Run the full emulator suite (auth + firestore + functions)
npm run serve
# UI:        http://localhost:4000
# Firestore: localhost:8080
# Auth:      localhost:9099
# Functions: localhost:5001

# Deploy (requires `firebase login` first)
npm run deploy
```

---

## Repository layout

| Path | Purpose |
|---|---|
| `firebase.json` | Top-level Firebase project config (rules path, emulator ports, predeploy hooks). |
| `.firebaserc` | Maps the `default` project alias to `geolocoffee`. |
| `firestore.rules` | Firestore security rules (deployed via `firebase deploy --only firestore:rules`). |
| `firestore.indexes.json` | Composite indexes. Empty today — Firestore auto-indexes single-field queries, and our current queries don't need composite ones. Add entries here as new filtered queries land. |
| `functions/src/` | TypeScript source for every Cloud Function. |
| `functions/lib/` | Build output (`tsc`). Gitignored. |
| `functions/eslint.config.mjs` | Flat ESLint config — TypeScript-aware, strict by design (`--max-warnings 0`). |
| `functions/tsconfig.json` | Strict TypeScript compiler config. Every `noUnused*` and `strict*` flag is on. Covers `src/**/*`, tests included, and is what ts-jest typechecks against. |
| `functions/tsconfig.build.json` | Same config minus `*.test.ts`. Used by `npm run build` so test doubles never reach the deployed bundle. |
| `functions/jest.config.cjs` | ts-jest setup. Tests share the production compiler settings, so a `noUnused*` violation fails a test run too. |
| `functions/.nvmrc` | Pins Node 22 for local work — the same major the functions run on in production. |

---

## Why TypeScript, not JavaScript

Cloud Functions run on production servers we can't easily roll back.
The cost asymmetry between catching a bug at compile time vs. at run
time (where it might charge real money to wrong currency rates,
or break a daily cron) is huge. TypeScript with `strict` + the
`noUnused*` set catches most "did you forget to await this Promise"
classes of bug before they ship.

Linting is also wired with `--max-warnings 0` so CI fails on any
warning, not just errors.

---

## Tooling

Firebase CLI is **not** installed globally. It's a `devDependency`
of the `functions` package, so any contributor who runs
`npm install` in `functions/` gets the right pinned version. Invoke
it via npm scripts (`npm run serve`, `npm run deploy`) or directly:

```bash
./node_modules/.bin/firebase <command>
```

---

## Local emulator workflow

The full suite (`npm run serve`) starts:

| Emulator | Port | Notes |
|---|---|---|
| Authentication | 9099 | Pre-populated with no users; sign in via the iOS app pointed at the emulator. |
| Firestore | 8080 | Enforces `firestore.rules`. Run `firebase emulators:exec --only firestore "npm test"` for rule tests. |
| Functions | 5001 | Hot-reloads on TypeScript changes when `npm run build:watch` runs in another terminal. |
| UI | 4000 | Browse data, view function logs, replay events. |

To point the iOS app at the emulator, add this snippet inside
`CoffeeApp.configureFirestore` behind a `#if DEBUG` flag (we'll wire
it in C29 when emulator-driven integration tests land):

```swift
#if DEBUG
let settings = firestore.settings
settings.host = "localhost:8080"
settings.cacheSettings = MemoryCacheSettings()
settings.isSSLEnabled = false
firestore.settings = settings
#endif
```

---

## Deployment

```bash
firebase login                       # one-time, per machine
firebase use default                 # selects geolocoffee
npm run deploy                       # deploys all functions
firebase deploy --only firestore     # rules + indexes only
firebase deploy --only firestore:rules
```

The `predeploy` hook in `firebase.json` runs `npm run lint && npm
run build` automatically before each deploy — broken code can't
ship.

---

## Adding a new function

1. Create `functions/src/<feature>/<name>.ts`.
2. Export a function from there (HTTPS, scheduled, Firestore
   trigger, …) using the **Firebase Functions v2** API. Reach for v1
   only when v2 has no equivalent, as with the Auth delete trigger.
3. Split orchestration from the trigger: a pure `run<Name>` that
   takes an injected deps object, plus a thin wrapper that supplies
   the `firebase-admin` calls. That is what makes the logic testable
   without emulators.
4. Re-export it from `functions/src/index.ts`.
5. Add unit tests next to the implementation (suffix `.test.ts`).
6. `npm run typecheck && npm run lint && npm test` to verify.

---

## Production functions

Everything runs in **`europe-west1`** — the location of the Firestore
database and the default Storage bucket. Firestore triggers are
rejected at deploy time if the function region differs from the
database region, and co-location keeps the nightly bucket scan free
of cross-region egress.

| Function | Gen | Trigger | Schedule / event | Purpose |
|---|---|---|---|---|
| `recordDeleted` | 2 | Firestore | `onDocumentDeleted` of `/users/{uid}/records/{recordID}` | Lists `users/{uid}/records/{recordID}/` in Storage and deletes every blob. Idempotent — re-fires on a tombstone are no-ops. |
| `storagePhotoOrphanReaper` | 2 | Cloud Scheduler | Daily, 03:00 UTC | Walks `users/` in Storage, groups blobs by `(uid, recordID)`, deletes those whose Firestore parent doc is gone. Compensates for client-side rollbacks that didn't reach `delete()`. |
| `userDeleted` | 1 | Auth | `auth.user().onDelete` | Erases `/users/{uid}` and every subcollection, then sweeps `users/{uid}/` in Storage. Closes the GDPR gap left by `Auth.deleteUser()`, which only removes the auth record. |
| `guestAccountReaper` | 2 | Cloud Scheduler | Monthly, 04:00 UTC on the 1st | Deletes anonymous accounts with no token refresh for 365 days, erasing their data first and their Auth record second. Capped at 500 deletions per run. |

The runtime is **Node 22**. Node 20 is decommissioned on 2026-10-30,
after which it can no longer be deployed at all — `engines.node` in
`functions/package.json` and `runtime` in `firebase.json` have to
agree, and both were moved off 20 well ahead of that date.

There is no FX function. C24 shipped `fxRefresh`, which wrote daily
rates to `/fx/{date}`, but it never reached production: the deploy
was blocked on the Spark plan, and C89.5 moved exchange rates to a
direct client-side fetch (`RemoteFXService` → jsDelivr CDN) instead.
The TypeScript was deleted when Blaze finally landed rather than
deployed, and the client-side reader plus the `/fx/{date}` security
rule followed — nothing reads or writes that collection any more.

### Photo cleanup design notes

`recordDeleted` deliberately does **not** parse `photoURLs` from
the deleted document. It lists the prefix instead so it picks up:

- photos that uploaded successfully but never made it into the
  record (eg. a `submit()` that crashed between upload and the
  Firestore write);
- inconsistent state from earlier client bugs;
- photos uploaded by future code paths that the deleted doc's
  schema never mentioned.

`storagePhotoOrphanReaper` is the safety net. The reactive trigger
covers 99% of cleanup; the reaper handles the residual cases:

- submit-rollback paths whose `delete(url:)` itself failed and got
  swallowed by the client;
- account deletion paths that don't iterate records;
- manual data corrections / migrations done in the console.

`retryCount: 0` on the reaper because the function is idempotent
and runs again every day anyway — retrying a one-off failure
would double the daily list-bucket cost without any benefit.

### Account-deletion cascade design notes

`userDeleted` is the one **1st-gen** function in the codebase.
Firebase has never shipped a v2 equivalent: `v2/identity` only has
the blocking `beforeUserCreated` / `beforeUserSignedIn` hooks, with
no delete counterpart. Mixing a single gen-1 function into a gen-2
codebase is supported and deploys from the same source tree.

A callable invoked by the app right before `Auth.deleteUser()` was
rejected as the alternative: it leaks data whenever the app is
killed, drops connectivity, or crashes between the two calls, which
are exactly the moments a deletion flow tends to be interrupted. The
Auth trigger also covers deletions made from the console or the
Admin SDK.

Order is **Firestore first, Storage second**, and that matters. If
the Storage sweep dies halfway, the leftover blobs are now
parentless and `storagePhotoOrphanReaper` deletes them on its next
nightly pass — the failure heals itself. The reverse order has no
safety net: Firestore documents whose owner is gone are invisible to
every sweeper we have, so a crash would strand personal data
indefinitely.

The price of that order is that `recursiveDelete` fires
`recordDeleted` once per record, and those invocations race the
cascade for the same blobs. `userDeleted` therefore deletes with
`ignoreNotFound: true`. The duplicated work is harmless, and one
extra invocation per record is nothing next to how rarely accounts
are deleted.

### Guest-account reaper design notes

Anonymous sign-in hands every visitor a real uid, and the app stores
records under it. Most are never upgraded and never come back — the
app is deleted, the phone is wiped, the Keychain entry is lost on a
restore, or the person signs out of the guest session, which is a
one-way door because there is no credential to sign back in with.
Nothing removed those accounts, so they accumulated in Auth forever,
each still holding whatever its owner logged before walking away.
That is personal data retained with no purpose and no way for its
owner to reach it.

**Which accounts count as guests.** Empty `providerData`, no email,
no phone number. Linking any provider populates all three, so one
check would do; the reaper tests all three because a false positive
here deletes a real person's account.

**Which timestamp counts as activity.** `lastRefreshTime`, not
`lastSignInTime`. A guest signs in exactly once, at creation, and the
session then persists indefinitely — an account in daily use would
look untouched since the day it was made. The ID token, by contrast,
is renewed roughly hourly while the app is open. When every timestamp
is missing or unparseable the account is **spared**, not reaped: the
two possible mistakes are not symmetric.

**Why it erases the data itself** instead of leaning on `userDeleted`.
Single-user `deleteUser()` does fire that trigger, so this could have
been a one-liner. But Firebase already ships one API where the trigger
silently does not fire — bulk `deleteUsers()` skips it by design — so
delivery is a behaviour that depends on which call you happen to make.
And a trigger that fails leaves records whose owner no longer exists:
invisible to the client, invisible to the photo reaper, unreachable by
any future sweep. The reaper therefore erases data first and drops the
Auth record second, and a guest whose data will not erase keeps their
account for the next run rather than becoming an orphan. `userDeleted`
still fires afterwards and finds nothing to do.

**Safety rails.** A per-run ceiling of 500 deletions, so a bad
predicate takes out at most that many and shows up in the logs as a
suspiciously round number while everything else is still there. Plus
a dry-run mode: set `GUEST_REAPER_DRY_RUN=true` in the function's
environment and the run reports what it *would* destroy without
touching anything. Intended for the first production run, since the
predicate depends on Auth metadata whose shape we can only assume
until we have seen it.

Set it in `functions/.env` (gitignored), deploy, then trigger the job
by hand rather than waiting for the 1st of the month:

```bash
echo 'GUEST_REAPER_DRY_RUN=true' >> functions/.env
firebase deploy --only functions:guestAccountReaper
gcloud scheduler jobs run firebase-schedule-guestAccountReaper-europe-west1 \
  --location europe-west1
firebase functions:log --only guestAccountReaper
```

The `guestReaper: sweep complete` line carries the tally. The number
to read first is `guestsWithoutRefreshTime`: it is the one assumption
unit tests cannot check. If Auth turns out not to populate
`lastRefreshTime`, every guest gets judged on their creation date
instead, and a year-old account in daily use would be reaped. A large
value there means stop and rethink, not "drop the flag and let it
rip". Once the numbers look right, remove the variable and redeploy.

---

---

## Environment variables / secrets

Stored via `firebase functions:secrets:set <NAME>`, retrieved at
runtime with `defineSecret`. Never commit secrets — `.env` files
are gitignored, and Firebase's secret manager is the canonical
home for production credentials.
