import { describe, expect, test } from "@jest/globals";
import { runEraseCommunity, type CommunityErasureDeps } from "./erasure.js";

describe("runEraseCommunity", () => {
  test("removes marks, reports by and about the person, then the profile", async () => {
    const cheers = new Set(["p1/u1", "p2/u1", "p1/bob"]);
    const reports = new Map([
      ["post_p9_u1", { reporterID: "u1", authorID: "carol" }],
      ["post_u1_r1_bob", { reporterID: "bob", authorID: "u1" }],
      ["profile_u1_dave", { reporterID: "dave", authorID: "u1" }],
      ["post_p7_erin", { reporterID: "erin", authorID: "carol" }],
    ]);
    const steps: string[] = [];
    const deps: CommunityErasureDeps = {
      listSavedPostIDs: async () => ["p1", "p2", "gone"],
      deleteCheer: async (postID, uid) => { cheers.delete(`${postID}/${uid}`); },
      listReportIDs: async (field, uid) =>
        [...reports.entries()].filter(([, r]) => r[field] === uid).map(([id]) => id),
      deleteReport: async (id) => { reports.delete(id); },
      deleteHiddenMarks: async (uid) => { steps.push(`marks:${uid}`); },
      deleteProfile: async (uid) => { steps.push(`profile:${uid}`); },
    };
    const result = await runEraseCommunity("u1", deps);
    expect([...cheers]).toEqual(["p1/bob"]);
    expect([...reports.keys()]).toEqual(["post_p7_erin"]);
    expect(steps).toEqual(["marks:u1", "profile:u1"]);
    expect(result).toEqual({ cheers: 3, reports: 3 });
  });
});
