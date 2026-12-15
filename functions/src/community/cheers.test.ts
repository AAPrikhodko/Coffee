import { runSyncCheers, type CheersDeps } from "./cheers.js";
import type { ExistingPost, ProfileStats } from "./feedPost.js";

const place = { name: "Fabrika", cityName: "Tbilisi", countryCode: "GE", mapItemID: "m1", placeTypeID: "cafe" };

function post(id: string, authorID: string, cheersCount: number, status = "visible"): ExistingPost {
  return {
    id,
    authorID,
    cheersCount,
    recordCreatedAt: new Date("2026-12-15T10:00:00Z"),
    status,
    photoSources: [],
    photoPaths: [],
    place,
  };
}

interface World {
  posts: Map<string, ExistingPost>;
  cheers: Map<string, number>;
  stats: Map<string, { stats: ProfileStats; postCount: number }>;
  countWrites: number;
}

function deps(w: World): CheersDeps {
  return {
    loadPost: async (id) => w.posts.get(id) ?? null,
    listAuthorPosts: async (uid) => [...w.posts.values()].filter((p) => p.authorID === uid),
    // A visible post stands in for its record.
    listAuthorRecords: async (uid) =>
      [...w.posts.values()].filter((p) => p.authorID === uid && p.status === "visible"),
    loadCustomDrink: async () => null,
    writeStats: async (uid, stats, postCount) => {
      w.stats.set(uid, { stats, postCount });
    },
    countCheers: async (id) => w.cheers.get(id) ?? 0,
    setCheersCount: async (id, count) => {
      w.countWrites += 1;
      const existing = w.posts.get(id);
      if (existing) w.posts.set(id, { ...existing, cheersCount: count });
    },
  };
}

function world(): World {
  return {
    posts: new Map([
      ["alice_1", post("alice_1", "alice", 0)],
      ["alice_2", post("alice_2", "alice", 4)],
      ["alice_3", post("alice_3", "alice", 7, "hidden")],
      ["bob_1", post("bob_1", "bob", 2)],
    ]),
    cheers: new Map([["alice_1", 3], ["alice_2", 4], ["alice_3", 7], ["bob_1", 2]]),
    stats: new Map(),
    countWrites: 0,
  };
}

describe("runSyncCheers", () => {
  test("recounts the post and refreshes the author's cheers on visible posts", async () => {
    const w = world();
    expect(await runSyncCheers("alice_1", deps(w))).toBe("counted");
    expect(w.posts.get("alice_1")?.cheersCount).toBe(3);
    const written = w.stats.get("alice");
    expect(written?.stats.cheers).toBe(7);
    expect(written?.stats.cups).toBe(2);
    expect(written?.postCount).toBe(3);
    expect(w.stats.has("bob")).toBe(false);
  });

  test("a taken-back cheer lowers the count", async () => {
    const w = world();
    w.cheers.set("bob_1", 1);
    await runSyncCheers("bob_1", deps(w));
    expect(w.posts.get("bob_1")?.cheersCount).toBe(1);
    expect(w.stats.get("bob")?.stats.cheers).toBe(1);
  });

  test("an unchanged count is not rewritten", async () => {
    const w = world();
    await runSyncCheers("alice_2", deps(w));
    expect(w.countWrites).toBe(0);
    expect(w.stats.get("alice")?.stats.cheers).toBe(4);
  });

  test("a deleted post is skipped", async () => {
    const w = world();
    expect(await runSyncCheers("gone_1", deps(w))).toBe("skipped");
    expect(w.stats.size).toBe(0);
  });
});
