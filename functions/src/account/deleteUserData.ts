/**
 * Account-deletion cascade.
 *
 * `Auth.deleteUser()` on the client removes the authentication
 * record and nothing else. Everything the user actually created
 * lives outside Auth:
 *
 * - Firestore: `/users/{uid}` plus the `records`, `drinkTypes`,
 *   `drinkSizes`, `placeTypes` and `recentPlaces` subcollections.
 * - Storage: every blob under `users/{uid}/`.
 * - Community (C145): the public profile (and with it every post and
 *   feed photo), "Want to try" marks on others' posts, and reports by
 *   or about the person — see `community/erasure.ts`.
 *
 * Left alone, those become unreachable orphans — no client can read
 * them any more because the security rules key off `request.auth.uid`,
 * but they are still personal data sitting on disk. That is a GDPR
 * erasure failure, which matters because the project is deployed in
 * `europe-west1`.
 *
 * Why an Auth trigger and not a callable
 * --------------------------------------
 *
 * A callable invoked by the app just before `deleteUser()` would leak
 * data whenever the app is killed, loses connectivity, or crashes
 * between the two calls — exactly the moments a deletion flow is most
 * likely to be interrupted. The Auth trigger fires from the server
 * regardless of what the client does, and also covers deletions made
 * from the Firebase console or the Admin SDK.
 *
 * This is a 1st-gen trigger because Firebase has never shipped a v2
 * equivalent: `firebase-functions/v2/identity` only offers blocking
 * `beforeUserCreated` / `beforeUserSignedIn` hooks, with no delete
 * counterpart. Mixing one gen-1 function into an otherwise gen-2
 * codebase is supported and deploys from the same source tree.
 */

import * as functionsV1 from "firebase-functions/v1";
import { logger } from "firebase-functions";
import { getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { liveCommunityErasureDeps, runEraseCommunity } from "../community/erasure.js";

// MARK: - Pure deps

export interface UserDeletedDeps {
  /**
   * Deletes `/users/{uid}` together with every nested subcollection.
   * Modelled as one seam because `recursiveDelete` already handles
   * the traversal — enumerating collection names here would silently
   * miss any subcollection added later.
   */
  readonly deleteFirestoreTree: (uid: string) => Promise<void>;
  /** Returns Storage paths under the given prefix. */
  readonly listFiles: (prefix: string) => Promise<readonly string[]>;
  /** Deletes a single Storage path. Must tolerate a missing object. */
  readonly deleteFile: (path: string) => Promise<void>;
  /**
   * C145: erases the person's community traces. Runs first: it finds
   * their marks through `users/{uid}/wantToTry`, which the tree
   * deletion removes.
   */
  readonly eraseCommunity?: (uid: string) => Promise<void>;
}

// MARK: - Path layout

/** Everything a single user owns in Storage lives under this prefix. */
export function userStoragePrefix(uid: string): string {
  return `users/${uid}/`;
}

// MARK: - Orchestration

export interface UserDeletedResult {
  readonly blobsDeleted: number;
  readonly blobsAttempted: number;
}

/**
 * Erases every trace of `uid` from Firestore and Storage.
 *
 * Ordering is deliberate: **Firestore first, Storage second.**
 *
 * If the Storage sweep fails halfway, the leftover blobs are now
 * parentless, and the nightly `storagePhotoOrphanReaper` deletes them
 * on its next pass — the failure heals itself. The reverse order has
 * no such safety net: Firestore documents whose owner no longer
 * exists are invisible to every sweeper we have, so a crash would
 * strand personal data indefinitely.
 *
 * The cost of this ordering is that `recursiveDelete` fires the
 * `recordDeleted` trigger once per record, and those triggers race
 * this function for the same blobs. That is why `deleteFile` is
 * required to swallow "already gone" — the duplicated work is
 * harmless, and one extra invocation per record is negligible next to
 * how rarely accounts are deleted.
 *
 * Storage failures are logged per blob and never abort the sweep, so
 * one undeletable object cannot keep the rest of a user's photos on
 * disk. A Firestore failure is rethrown after the sweep completes so
 * it surfaces in Error Reporting rather than passing silently.
 */
export async function runUserDeleted(
  uid: string,
  deps: UserDeletedDeps,
): Promise<UserDeletedResult> {
  let firestoreError: unknown;
  if (deps.eraseCommunity) {
    try {
      await deps.eraseCommunity(uid);
    } catch (error) {
      firestoreError = error;
      logger.error("userDeleted: community erasure failed", {
        uid,
        error: error instanceof Error ? error.message : String(error),
      });
    }
  }
  try {
    await deps.deleteFirestoreTree(uid);
  } catch (error) {
    firestoreError ??= error;
    logger.error("userDeleted: Firestore cascade failed", {
      uid,
      error: error instanceof Error ? error.message : String(error),
    });
  }

  const paths = await deps.listFiles(userStoragePrefix(uid));
  let blobsDeleted = 0;
  for (const path of paths) {
    try {
      await deps.deleteFile(path);
      blobsDeleted += 1;
    } catch (error) {
      logger.error("userDeleted: failed to delete blob", {
        uid,
        path,
        error: error instanceof Error ? error.message : String(error),
      });
    }
  }

  if (firestoreError !== undefined) {
    throw firestoreError;
  }
  return { blobsDeleted, blobsAttempted: paths.length };
}

// MARK: - Live deps

/** Shared by `userDeleted` and the guest reaper. */
export function liveUserDeletedDeps(
  firestore: ReturnType<typeof getFirestore>,
  bucket: ReturnType<ReturnType<typeof getStorage>["bucket"]>,
): UserDeletedDeps {
  return {
    eraseCommunity: async (id) => {
      await runEraseCommunity(id, liveCommunityErasureDeps());
    },
    deleteFirestoreTree: async (id) => {
      await firestore.recursiveDelete(firestore.doc(`users/${id}`));
    },
    listFiles: async (prefix) => {
      const [files] = await bucket.getFiles({ prefix });
      return files.map((f) => f.name);
    },
    deleteFile: async (path) => {
      // `recordDeleted` may have removed the same blob moments ago.
      await bucket.file(path).delete({ ignoreNotFound: true });
    },
  };
}

// MARK: - Trigger

/**
 * Co-located with Firestore and the default bucket in `europe-west1`
 * so the cascade never pays cross-region egress while listing and
 * deleting a user's blobs.
 */
export const userDeleted = functionsV1
  .region("europe-west1")
  .auth.user()
  .onDelete(async (user) => {
    const uid = user.uid;
    const bucket = getStorage().bucket();
    const firestore = getFirestore();

    const result = await runUserDeleted(uid, liveUserDeletedDeps(firestore, bucket));

    logger.info("userDeleted: cascade complete", { uid, ...result });
  });
