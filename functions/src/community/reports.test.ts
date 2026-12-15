import { describe, expect, test } from "@jest/globals";
import type { ExistingPost, ProfileStats } from "./feedPost.js";
import { parseReport, runSyncReport, type Report, type ReportDeps } from "./reports.js";

const post = (id: string, authorID = "alice", status = "visible", reportCount = 0): ExistingPost => ({
  id, authorID, cheersCount: 0, reportCount, recordCreatedAt: new Date(0), status,
  photoSources: [], photoPaths: [],
  place: { name: null, cityName: "Paris", countryCode: "FR", mapItemID: null, placeTypeID: null },
});

function world(opts: { guests?: string[]; hiddenAlready?: number } = {}) {
  const posts = new Map<string, ExistingPost>([["p1", post("p1")]]);
  const reports = new Map<string, { report: Report; counted?: boolean }>();
  const w = {
    posts, reports,
    suspended: new Set<string>(),
    stats: new Map<string, ProfileStats>(),
    hiddenAlready: opts.hiddenAlready ?? 0,
  };
  const deps: ReportDeps = {
    loadPost: async (id) => posts.get(id) ?? null,
    listAuthorPosts: async (uid) => [...posts.values()].filter((p) => p.authorID === uid),
    listAuthorRecords: async () => [],
    loadCustomDrink: async () => null,
    writeStats: async (uid, stats) => { w.stats.set(uid, stats); },
    isGuest: async (uid) => (opts.guests ?? []).includes(uid),
    markReport: async (id, counted) => { const r = reports.get(id); if (r) r.counted = counted; },
    countPostReports: async (postID) =>
      [...reports.values()].filter((r) => r.counted && r.report.targetType === "post" && r.report.targetID === postID).length,
    setReportCount: async (postID, count, hide) => {
      const p = posts.get(postID);
      if (p) posts.set(postID, { ...p, reportCount: count, status: hide ? "hidden" : p.status });
    },
    countHiddenByReports: async () => w.hiddenAlready + [...posts.values()].filter((p) => p.status === "hidden").length,
    suspendPosting: async (uid) => { w.suspended.add(uid); },
  };
  const send = (reporterID: string, targetType = "post", targetID = "p1", authorID = "alice") => {
    const id = `${targetType}_${targetID}_${reporterID}`;
    const report = { reporterID, targetType, targetID, authorID };
    reports.set(id, { report });
    return runSyncReport(id, report, deps);
  };
  return { w, deps, send };
}

describe("syncReport", () => {
  test("three members' reports hide the post", async () => {
    const { w, send } = world();
    expect(await send("bob")).toBe("counted");
    expect(await send("carol")).toBe("counted");
    expect(w.posts.get("p1")?.reportCount).toBe(2);
    expect(await send("dave")).toBe("hidden");
    expect(w.posts.get("p1")?.status).toBe("hidden");
    expect(w.stats.has("alice")).toBe(true);
  });

  test("guests' reports wait for review and are not counted", async () => {
    const { w, send } = world({ guests: ["g1", "g2", "g3"] });
    for (const g of ["g1", "g2", "g3"]) expect(await send(g)).toBe("queued");
    expect(w.posts.get("p1")?.status).toBe("visible");
    expect(w.reports.get("post_p1_g1")?.counted).toBe(false);
  });

  test("profile reports only queue", async () => {
    const { w, send } = world();
    expect(await send("bob", "profile", "alice")).toBe("queued");
    expect(w.reports.get("profile_alice_bob")?.counted).toBe(false);
  });

  test("a third hidden post suspends the author", async () => {
    const { w, send } = world({ hiddenAlready: 2 });
    await send("bob");
    await send("carol");
    expect(await send("dave")).toBe("suspended");
    expect(w.suspended.has("alice")).toBe(true);
  });

  test("a report on a missing post or with the wrong author does nothing", async () => {
    const { send } = world();
    expect(await send("bob", "post", "nope")).toBe("skipped");
    expect(await send("bob", "post", "p1", "mallory")).toBe("skipped");
  });

  test("an already hidden post is not hidden again", async () => {
    const { w, send } = world();
    w.posts.set("p1", post("p1", "alice", "hidden", 3));
    expect(await send("erin")).toBe("counted");
  });

  test("parseReport needs every field", () => {
    expect(parseReport({ reporterID: "b", targetType: "post", targetID: "p", authorID: "a" })).not.toBeNull();
    expect(parseReport({ reporterID: "b", targetType: "post", targetID: "" , authorID: "a" })).toBeNull();
  });
});
