import { describe, expect, test } from "@jest/globals";
import { PUSH_WINDOW_MS, runCheersPush, type CheersPushDeps } from "./cheersPush.js";

function makeDeps(overrides: Partial<CheersPushDeps> = {}) {
  const sent: { tokens: readonly string[]; name: string; place: string | null }[] = [];
  const deleted: string[] = [];
  let last: Date | null = null;
  const now = new Date("2026-12-20T10:00:00Z");
  const deps: CheersPushDeps = {
    loadPost: async () => ({ authorID: "alice", status: "visible", placeName: "Casa" }),
    loadDisplayName: async () => "Bob K.",
    listTokens: async () => ["t1", "t2"],
    lastPushAt: async () => last,
    setLastPushAt: async (_uid, at) => { last = at; },
    send: async (tokens, message) => {
      sent.push({ tokens, name: message.cheererName, place: message.placeName });
      return ["t2"];
    },
    deleteToken: async (_uid, token) => { deleted.push(token); },
    now: () => now,
    ...overrides,
  };
  return { deps, sent, deleted, now, getLast: () => last };
}

describe("runCheersPush", () => {
  test("pings every device of the author and drops the tokens FCM rejects", async () => {
    const { deps, sent, deleted, now, getLast } = makeDeps();
    await expect(runCheersPush("p1", "bob", deps)).resolves.toBe("sent");
    expect(sent).toEqual([{ tokens: ["t1", "t2"], name: "Bob K.", place: "Casa" }]);
    expect(deleted).toEqual(["t2"]);
    expect(getLast()).toEqual(now);
  });

  test("a second save within the window is quiet; after it, pings again", async () => {
    const { deps, sent } = makeDeps();
    await runCheersPush("p1", "bob", deps);
    await expect(runCheersPush("p1", "carol", deps)).resolves.toBe("throttled");
    const later = { ...deps, now: () => new Date(Date.parse("2026-12-20T10:00:00Z") + PUSH_WINDOW_MS + 1) };
    await expect(runCheersPush("p2", "carol", later)).resolves.toBe("sent");
    expect(sent).toHaveLength(2);
  });

  test("hidden posts, own posts and authors without devices get nothing", async () => {
    const hidden = makeDeps({ loadPost: async () => ({ authorID: "alice", status: "hidden", placeName: null }) });
    await expect(runCheersPush("p1", "bob", hidden.deps)).resolves.toBe("skipped");
    const own = makeDeps();
    await expect(runCheersPush("p1", "alice", own.deps)).resolves.toBe("skipped");
    const none = makeDeps({ listTokens: async () => [] });
    await expect(runCheersPush("p1", "bob", none.deps)).resolves.toBe("noDevices");
    expect([...hidden.sent, ...own.sent, ...none.sent]).toEqual([]);
    expect(none.getLast()).toBeNull();
  });
});
