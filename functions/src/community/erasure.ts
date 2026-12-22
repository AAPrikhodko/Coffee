/**
 * C145 — what an erased account leaves in the community.
 *
 * Run by the account-deletion cascade (`userDeleted`, and the guest
 * reaper through it) **before** `/users/{uid}` is deleted, because the
 * "Want to try" list under it is how we find the person's marks:
 *
 * - `feed/{postID}/cheers/{uid}` on other people's posts, one per entry
 *   of `users/{uid}/wantToTry` (the two are written in one batch since
 *   2026-12-15). `syncCheers` then recounts each post.
 * - `reports` filed by the person, and reports about them or their
 *   posts: both name them, and the content they point at is going away.
 * - `hiddenPosts` marks of their hidden posts.
 * - `publicProfiles/{uid}`: deleting it makes `syncAuthorPosts` take
 *   every post and feed photo down.
 *
 * Their own posts also leave through `syncFeedPost` as the records go.
 * Others' "Hide author" entries for this uid stay: they point at
 * nobody and are cleared from Settings → Hidden authors.
 */

import { getFirestore } from "firebase-admin/firestore";

export interface CommunityErasureDeps {
  readonly listSavedPostIDs: (uid: string) => Promise<readonly string[]>;
  /** Must tolerate a missing document. */
  readonly deleteCheer: (postID: string, uid: string) => Promise<void>;
  /** Report ids whose `field` equals `uid`. */
  readonly listReportIDs: (field: "reporterID" | "authorID", uid: string) => Promise<readonly string[]>;
  readonly deleteReport: (reportID: string) => Promise<void>;
  readonly deleteHiddenMarks: (uid: string) => Promise<void>;
  readonly deleteProfile: (uid: string) => Promise<void>;
}

export interface CommunityErasureResult {
  readonly cheers: number;
  readonly reports: number;
}

export async function runEraseCommunity(uid: string, deps: CommunityErasureDeps): Promise<CommunityErasureResult> {
  const saved = await deps.listSavedPostIDs(uid);
  for (const postID of saved) await deps.deleteCheer(postID, uid);

  const reportIDs = new Set([
    ...(await deps.listReportIDs("reporterID", uid)),
    ...(await deps.listReportIDs("authorID", uid)),
  ]);
  for (const id of reportIDs) await deps.deleteReport(id);

  await deps.deleteHiddenMarks(uid);
  await deps.deleteProfile(uid);
  return { cheers: saved.length, reports: reportIDs.size };
}

export function liveCommunityErasureDeps(): CommunityErasureDeps {
  const db = getFirestore();
  return {
    listSavedPostIDs: async (uid) => {
      const refs = await db.collection(`users/${uid}/wantToTry`).listDocuments();
      return refs.map((ref) => ref.id);
    },
    deleteCheer: async (postID, uid) => {
      await db.doc(`feed/${postID}/cheers/${uid}`).delete();
    },
    listReportIDs: async (field, uid) => {
      const snap = await db.collection("reports").where(field, "==", uid).select().get();
      return snap.docs.map((doc) => doc.id);
    },
    deleteReport: async (reportID) => {
      await db.doc(`reports/${reportID}`).delete();
    },
    deleteHiddenMarks: async (uid) => {
      const snap = await db.collection("hiddenPosts").where("authorID", "==", uid).select().get();
      for (const doc of snap.docs) await doc.ref.delete();
    },
    deleteProfile: async (uid) => {
      // C146a: the push throttle goes with the profile.
      await db.doc(`publicProfiles/${uid}`).delete();
      await db.doc(`pushState/${uid}`).delete();
    },
  };
}
