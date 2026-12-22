/**
 * C144 — reports and auto-hide.
 *
 * A report is `/reports/{type}_{targetID}_{reporterID}`, one per person
 * per target, created by the app under the rules (anyone signed in,
 * guests included: App Review 1.2). Nobody but the backend and the
 * console reads them.
 *
 * `syncReport` follows every new report:
 * - The report is stamped `counted` (a member's report on a post) or
 *   not (a guest's, or a profile report): guests' reports and profile
 *   reports only wait for manual review.
 * - A post's counted reports are recounted (a count query, so a missed
 *   or repeated event never drifts the number) into `reportCount`. At
 *   three the post is hidden until reviewed (`status: hidden`,
 *   `hiddenReason: reports`).
 * - An author with three posts hidden by reports may not publish until
 *   reviewed (`postingSuspended` on the public profile; `syncFeedPost`
 *   already honours it).
 */

import { logger } from "firebase-functions";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { liveDeps, refreshMemberStats, type FeedDeps } from "./feedPost.js";

const REGION = "europe-west1";

/** Reports from different members that hide a post. */
export const HIDE_AT_REPORTS = 3;
/** Posts hidden by reports that suspend an author's publishing. */
export const SUSPEND_AT_HIDDEN = 3;

export interface Report {
  readonly reporterID: string;
  readonly targetType: string;
  readonly targetID: string;
  readonly authorID: string;
}

export interface ReportDeps extends Pick<FeedDeps,
  "loadPost" | "listAuthorPosts" | "listAuthorRecords" | "loadCustomDrink" | "writeStats"> {
  /** An anonymous account: no sign-in provider. */
  readonly isGuest: (uid: string) => Promise<boolean>;
  readonly markReport: (reportID: string, counted: boolean) => Promise<void>;
  readonly countPostReports: (postID: string) => Promise<number>;
  readonly setReportCount: (postID: string, count: number, hide: boolean) => Promise<void>;
  /** Including hidden posts the author has since taken down. */
  readonly countHiddenByReports: (authorID: string) => Promise<number>;
  readonly suspendPosting: (authorID: string) => Promise<void>;
}

export type ReportOutcome = "queued" | "counted" | "hidden" | "suspended" | "skipped";

export function parseReport(data: Record<string, unknown>): Report | null {
  const text = (key: string): string | null => (typeof data[key] === "string" && data[key] !== "" ? data[key] as string : null);
  const reporterID = text("reporterID");
  const targetType = text("targetType");
  const targetID = text("targetID");
  const authorID = text("authorID");
  if (!reporterID || !targetType || !targetID || !authorID) return null;
  return { reporterID, targetType, targetID, authorID };
}

export async function runSyncReport(
  reportID: string,
  report: Report | null,
  deps: ReportDeps,
): Promise<ReportOutcome> {
  if (!report) return "skipped";
  const counts = report.targetType === "post" && !(await deps.isGuest(report.reporterID));
  await deps.markReport(reportID, counts);
  if (!counts) return "queued";

  const post = await deps.loadPost(report.targetID);
  if (!post || post.authorID !== report.authorID) return "skipped";
  const count = await deps.countPostReports(report.targetID);
  const hide = count >= HIDE_AT_REPORTS && post.status === "visible";
  if (count !== post.reportCount || hide) await deps.setReportCount(report.targetID, count, hide);
  if (!hide) return "counted";

  // The hidden post no longer counts towards the author's cheers.
  const posts = (await deps.listAuthorPosts(post.authorID))
    .map((existing) => (existing.id === post.id ? { ...existing, status: "hidden" } : existing));
  await refreshMemberStats(post.authorID, deps, posts);

  if ((await deps.countHiddenByReports(post.authorID)) >= SUSPEND_AT_HIDDEN) {
    await deps.suspendPosting(post.authorID);
    return "suspended";
  }
  return "hidden";
}

function liveReportDeps(): ReportDeps {
  const db = getFirestore();
  const feed = liveDeps();
  return {
    loadPost: feed.loadPost,
    listAuthorPosts: feed.listAuthorPosts,
    listAuthorRecords: feed.listAuthorRecords,
    loadCustomDrink: feed.loadCustomDrink,
    writeStats: feed.writeStats,
    isGuest: async (uid) => {
      try {
        return (await getAuth().getUser(uid)).providerData.length === 0;
      } catch {
        return true; // A deleted account's report is not counted.
      }
    },
    markReport: async (reportID, counted) => {
      await db.doc(`reports/${reportID}`).update({ counted, processedAt: FieldValue.serverTimestamp() });
    },
    countPostReports: async (postID) => {
      const snap = await db.collection("reports")
        .where("targetType", "==", "post")
        .where("targetID", "==", postID)
        .where("counted", "==", true)
        .count().get();
      return snap.data().count;
    },
    setReportCount: async (postID, count, hide) => {
      const data: Record<string, unknown> = { reportCount: count };
      if (hide) {
        data["status"] = "hidden";
        data["hiddenReason"] = "reports";
        data["hiddenAt"] = FieldValue.serverTimestamp();
      }
      // The post may have been deleted meanwhile; never recreate it.
      await db.doc(`feed/${postID}`).update(data).catch((error: unknown) => {
        if ((error as { code?: number }).code !== 5) throw error;
      });
    },
    countHiddenByReports: async (authorID) => {
      const counts = await Promise.all(["feed", "hiddenPosts"].map((name) =>
        db.collection(name)
          .where("authorID", "==", authorID)
          .where("hiddenReason", "==", "reports")
          .count().get()));
      return counts.reduce((sum, snap) => sum + snap.data().count, 0);
    },
    suspendPosting: async (authorID) => {
      await db.doc(`publicProfiles/${authorID}`).update({
        postingSuspended: true,
        postingSuspendedAt: FieldValue.serverTimestamp(),
      }).catch((error: unknown) => {
        if ((error as { code?: number }).code !== 5) throw error;
      });
    },
  };
}

export const syncReport = onDocumentCreated(
  { document: "reports/{reportID}", region: REGION },
  async (event) => {
    const reportID = event.params.reportID;
    const outcome = await runSyncReport(reportID, parseReport(event.data?.data() ?? {}), liveReportDeps());
    logger.info("syncReport", { reportID, outcome });
  },
);
