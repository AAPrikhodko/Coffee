/**
 * C142 — Cheers.
 *
 * A cheer is `/feed/{postID}/cheers/{uid}`, one per person per post,
 * written by the app under the rules (members only, not on your own
 * post, only on a visible post). `syncCheers` follows every cheer
 * added or taken back: it recounts the post's cheers (a count query,
 * so a missed or repeated event can never drift the number) and
 * refreshes the author's `stats.cheers` with the other profile stats.
 *
 * Deleting a post deletes its cheers recursively; those events find
 * no post and do nothing.
 */

import { logger } from "firebase-functions";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { getFirestore } from "firebase-admin/firestore";
import { liveDeps, refreshMemberStats, type FeedDeps } from "./feedPost.js";
import { liveCheersPushDeps, runCheersPush } from "./cheersPush.js";

const REGION = "europe-west1";

export interface CheersDeps extends Pick<FeedDeps,
  "loadPost" | "listAuthorPosts" | "listAuthorRecords" | "loadCustomDrink" | "writeStats"> {
  readonly countCheers: (postID: string) => Promise<number>;
  readonly setCheersCount: (postID: string, count: number) => Promise<void>;
}

export type CheersOutcome = "counted" | "skipped";

export async function runSyncCheers(postID: string, deps: CheersDeps): Promise<CheersOutcome> {
  const post = await deps.loadPost(postID);
  if (!post || !post.authorID) return "skipped";
  const count = await deps.countCheers(postID);
  if (count !== post.cheersCount) await deps.setCheersCount(postID, count);
  const posts = (await deps.listAuthorPosts(post.authorID))
    .map((existing) => (existing.id === postID ? { ...existing, cheersCount: count } : existing));
  await refreshMemberStats(post.authorID, deps, posts);
  return "counted";
}

function liveCheersDeps(): CheersDeps {
  const db = getFirestore();
  const feed = liveDeps();
  return {
    loadPost: feed.loadPost,
    listAuthorPosts: feed.listAuthorPosts,
    listAuthorRecords: feed.listAuthorRecords,
    loadCustomDrink: feed.loadCustomDrink,
    writeStats: feed.writeStats,
    countCheers: async (postID) => {
      const snap = await db.collection(`feed/${postID}/cheers`).count().get();
      return snap.data().count;
    },
    setCheersCount: async (postID, count) => {
      // The post may have been deleted meanwhile; never recreate it.
      await db.doc(`feed/${postID}`).update({ cheersCount: count }).catch((error: unknown) => {
        if ((error as { code?: number }).code !== 5) throw error;
      });
    },
  };
}

export const syncCheers = onDocumentWritten(
  { document: "feed/{postID}/cheers/{uid}", region: REGION, retry: false },
  async (event) => {
    const postID = event.params["postID"];
    if (typeof postID !== "string") return;
    // Only an added or a taken-back cheer changes the count.
    if (event.data?.before?.exists === event.data?.after?.exists) return;
    const outcome = await runSyncCheers(postID, liveCheersDeps());
    if (outcome === "counted") logger.info("syncCheers", { postID });

    // C146a: a new save pings the author; a push failure never fails the count.
    const uid = event.params["uid"];
    if (!event.data?.after?.exists || typeof uid !== "string") return;
    try {
      const push = await runCheersPush(postID, uid, liveCheersPushDeps());
      logger.info("cheersPush", { postID, outcome: push });
    } catch (error) {
      logger.error("cheersPush failed", { postID, error: String(error) });
    }
  },
);
