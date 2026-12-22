import {
  computeStats,
  isPublishable,
  parseRecord,
  postID,
  recordPhotoPath,
  runSyncAuthorPosts,
  runSyncFeedPost,
  type AuthorProfile,
  type ExistingPost,
  memberStats,
  streetAddress,
  type FeedDeps,
  type HiddenMark,
  type PostFields,
} from "./feedPost.js";

// MARK: - Fakes

const UID = "alice";
const RID = "11111111-2222-3333-4444-555555555555";
const JOINED = new Date("2026-12-14T10:00:00Z");

function photoURL(uid: string, recordID: string, name: string): string {
  const path = encodeURIComponent(`users/${uid}/records/${recordID}/${name}`);
  return `https://firebasestorage.googleapis.com/v0/b/geolocoffee.appspot.com/o/${path}?alt=media&token=t`;
}

function recordData(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    userID: UID,
    drinkTypeID: "flat_white",
    drinkSizeID: "medium",
    priceAmount: "4.5",
    priceCurrency: "GEL",
    date: new Date("2026-12-14T11:00:00Z"),
    createdAt: new Date("2026-12-14T11:00:00Z"),
    updatedAt: new Date("2026-12-14T11:00:00Z"),
    rating: 5,
    notes: "private thoughts",
    place: {
      id: "p1",
      name: "Coffeesta",
      address: "1 Rustaveli Ave",
      coordinates: { latitude: 41.7, longitude: 44.8 },
      cityName: "Tbilisi",
      countryCode: "GE",
      placeTypeID: "cafe",
      mapItemID: "m1",
    },
    ...overrides,
  };
}

function profile(overrides: Partial<AuthorProfile> = {}): AuthorProfile {
  return {
    displayName: "Alice B.",
    avatarURL: null,
    countryCode: "GE",
    joinedAt: JOINED,
    postsClearedAt: null,
    postingSuspended: false,
    ...overrides,
  };
}

type StoredPost = PostFields & { status: string; hiddenReason?: string | null; reportCount?: number };

interface World {
  profiles: Map<string, AuthorProfile>;
  posts: Map<string, StoredPost>;
  marks: Map<string, HiddenMark>;
  files: Set<string>;
  unsafe: Set<string>;
  visionDown: boolean;
  stats: Map<string, { cups: number; postCount: number }>;
  relabelled: string[];
  copies: number;
}

function world(): World {
  return {
    profiles: new Map([[UID, profile()]]),
    posts: new Map(),
    marks: new Map(),
    files: new Set([`users/${UID}/records/${RID}/photo_1.jpg`, `users/${UID}/records/${RID}/photo_2.jpg`]),
    unsafe: new Set(),
    visionDown: false,
    stats: new Map(),
    relabelled: [],
    copies: 0,
  };
}

function asExisting(id: string, post: StoredPost): ExistingPost {
  return {
    id,
    authorID: post.authorID,
    cheersCount: 0,
    recordCreatedAt: post.recordCreatedAt,
    status: post.status,
    hiddenReason: post.hiddenReason ?? null,
    reportCount: post.reportCount ?? 0,
    photoSources: post.photoSources,
    photoPaths: post.photoPaths,
    place: post.place,
  };
}

function deps(w: World): FeedDeps {
  return {
    loadProfile: async (uid) => w.profiles.get(uid) ?? null,
    loadPost: async (id) => {
      const post = w.posts.get(id);
      return post ? asExisting(id, post) : null;
    },
    loadCustomDrink: async (_uid, drinkTypeID) =>
      drinkTypeID === "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee" ? { name: "Raf", emoji: "🥛" } : null,
    writePost: async (id, fields, isNew, hidden) => {
      if (isNew) {
        w.posts.set(id, { ...fields, ...(hidden ? { status: "hidden", ...hidden } : { status: "visible" }) });
        w.marks.delete(id);
      } else {
        const old = w.posts.get(id);
        w.posts.set(id, {
          ...fields, status: old?.status ?? "visible",
          hiddenReason: old?.hiddenReason ?? null, reportCount: old?.reportCount ?? 0,
        });
      }
    },
    loadHiddenMark: async (id) => w.marks.get(id) ?? null,
    saveHiddenMark: async (id, mark) => { w.marks.set(id, mark); },
    deletePost: async (id) => {
      w.posts.delete(id);
    },
    copyPhoto: async (source, destination) => {
      if (!w.files.has(source)) throw new Error(`missing ${source}`);
      w.files.add(destination);
      if (source.endsWith("photo_2.jpg") && w.unsafe.has("photo_2")) w.unsafe.add(destination);
      return `https://cdn/${destination}`;
    },
    isPhotoSafe: async (path) => {
      if (w.visionDown) throw new Error("Vision 403");
      return !w.unsafe.has(path);
    },
    deleteFile: async (path) => {
      w.files.delete(path);
    },
    listAuthorPosts: async (uid) =>
      [...w.posts.entries()].filter(([, post]) => post.authorID === uid).map(([id, post]) => asExisting(id, post)),
    // Records stand in through the posts made from them.
    listAuthorRecords: async (uid) =>
      [...w.posts.entries()].filter(([, post]) => post.authorID === uid)
        .map(([id, post]) => ({ id, status: "visible", drinkTypeID: post.drinkTypeID, place: post.place })),
    writeStats: async (uid, stats, postCount) => {
      w.stats.set(uid, { cups: stats.cups, postCount });
    },
    updateAuthorOnPosts: async (ids, author) => {
      for (const id of ids) {
        const post = w.posts.get(id);
        if (post) {
          w.posts.set(id, {
            ...post,
            authorDisplayName: author.displayName,
            authorAvatarURL: author.avatarURL,
            authorCountryCode: author.countryCode,
          });
          w.relabelled.push(id);
        }
      }
    },
    makeSuffix: () => `v${++w.copies}`,
  };
}

const ID = postID(UID, RID);

// MARK: - Pure helpers

describe("recordPhotoPath", () => {
  test("accepts only this record's own photos", () => {
    expect(recordPhotoPath(photoURL(UID, RID, "photo_1.jpg"), UID, RID))
      .toBe(`users/${UID}/records/${RID}/photo_1.jpg`);
    expect(recordPhotoPath(photoURL("bob", RID, "photo_1.jpg"), UID, RID)).toBeNull();
    expect(recordPhotoPath(photoURL(UID, "other", "photo_1.jpg"), UID, RID)).toBeNull();
    expect(recordPhotoPath(photoURL(UID, RID, "../../bob/x.jpg"), UID, RID)).toBeNull();
    expect(recordPhotoPath("https://example.com/cat.jpg", UID, RID)).toBeNull();
  });
});

describe("parseRecord", () => {
  test("keeps what a post shows and nothing private", () => {
    const record = parseRecord(recordData(), UID, RID);
    expect(record).not.toBeNull();
    expect(JSON.stringify(record)).not.toMatch(/private thoughts|41\.7/);
    expect(record?.place.name).toBe("Coffeesta");
    // 2026-12-15: the address is shared, so Maps can find the place.
    expect(record?.place.address).toBe("1 Rustaveli Ave");
  });

  test("a coordinates fallback is never shared as an address", () => {
    expect(streetAddress("41.7151, 44.8271")).toBeNull();
    expect(streetAddress("-33.86,151.2")).toBeNull();
    expect(streetAddress("Nevsky pr., 28, Saint Petersburg")).toBe("Nevsky pr., 28, Saint Petersburg");
  });

  test("a record without a drink or date is unusable", () => {
    expect(parseRecord(recordData({ drinkTypeID: "" }), UID, RID)).toBeNull();
    expect(parseRecord(recordData({ createdAt: null }), UID, RID)).toBeNull();
  });
  test("local hour is kept when valid (C143)", () => {
    expect(parseRecord(recordData({ localHour: 9 }), UID, RID)?.localHour).toBe(9);
    expect(parseRecord(recordData({ localHour: 24 }), UID, RID)?.localHour).toBeNull();
    expect(parseRecord(recordData(), UID, RID)?.localHour).toBeNull();
  });
});

describe("isPublishable", () => {
  const record = parseRecord(recordData(), UID, RID);

  test("a member's new record is published", () => {
    expect(isPublishable(record, profile())).toBe(true);
  });

  test("records from before joining stay private", () => {
    expect(isPublishable(record, profile({ joinedAt: new Date("2026-12-15T00:00:00Z") }))).toBe(false);
  });

  test("records before 'Remove my posts' stay out; later ones go in", () => {
    expect(isPublishable(record, profile({ postsClearedAt: new Date("2026-12-14T12:00:00Z") }))).toBe(false);
    expect(isPublishable(record, profile({ postsClearedAt: new Date("2026-12-14T10:30:00Z") }))).toBe(true);
  });

  test("coffee logged over a day late stays out; within a day goes in", () => {
    const saved = new Date("2026-12-14T11:00:00Z");
    const late = parseRecord(recordData({ createdAt: saved, date: new Date("2026-12-13T10:59:00Z") }), UID, RID);
    expect(isPublishable(late, profile())).toBe(false);
    const sameDay = parseRecord(recordData({ createdAt: saved, date: new Date("2026-12-13T11:00:00Z") }), UID, RID);
    expect(isPublishable(sameDay, profile())).toBe(true);
  });

  test("non-members, suspended authors and opted-out records are skipped", () => {
    expect(isPublishable(record, null)).toBe(false);
    expect(isPublishable(record, profile({ postingSuspended: true }))).toBe(false);
    const optedOut = parseRecord(recordData({ share: { enabled: false } }), UID, RID);
    expect(isPublishable(optedOut, profile())).toBe(false);
  });
});

describe("memberStats", () => {
  test("counts every record, cheers only from visible posts", () => {
    const place = (cityName: string, countryCode: string, mapItemID: string) =>
      ({ name: "X", cityName, countryCode, mapItemID, placeTypeID: "cafe" });
    const rec = (id: string, p: ReturnType<typeof place>) => ({ id, status: "visible", drinkTypeID: "latte", place: p });
    const post = (id: string, cheersCount: number, status: string): ExistingPost =>
      ({ id, authorID: UID, cheersCount, recordCreatedAt: JOINED, status, photoSources: [], photoPaths: [], place: place("Paris", "FR", "m") });
    const stats = memberStats(
      [rec("1", place("Tbilisi", "GE", "a")), rec("2", place("Paris", "FR", "b")), rec("3", place("Paris", "FR", "b"))],
      [post("p1", 2, "visible"), post("p2", 5, "hidden")],
    );
    expect(stats).toEqual(expect.objectContaining({ cups: 3, countries: 2, cities: 2, places: 2, cheers: 2 }));
    expect(stats.highlights.topCity).toEqual({ cityName: "Paris", countryCode: "FR" });
  });
});

describe("computeStats", () => {
  test("counts visible posts by country, city and place", () => {
    const place = (name: string, cityName: string, countryCode: string, mapItemID: string | null) =>
      ({ name, cityName, countryCode, mapItemID, placeTypeID: "cafe" });
    const post = (id: string, p: ReturnType<typeof place>, status = "visible"): ExistingPost =>
      ({ id, authorID: UID, cheersCount: Number(id), recordCreatedAt: JOINED, status, photoSources: [], photoPaths: [], place: p });
    const stats = computeStats([
      post("1", place("A", "Tbilisi", "GE", "m1")),
      post("2", place("A", "Tbilisi", "GE", "m1")),
      post("3", place("B", "Batumi", "GE", null)),
      post("4", place("C", "Paris", "FR", "m3")),
      post("5", place("D", "Rome", "IT", "m4"), "hidden"),
    ]);
    expect(stats).toEqual(expect.objectContaining({ cups: 4, countries: 2, cities: 3, places: 3, cheers: 10 }));
    expect(stats.highlights.countryCodes).toEqual(["FR", "GE"]);
  });
});

// MARK: - Record → post

describe("runSyncFeedPost", () => {
  test("publishes a member's record with copied photos and no private fields", async () => {
    const w = world();
    const data = recordData({ photoURLs: [photoURL(UID, RID, "photo_1.jpg"), photoURL(UID, RID, "photo_2.jpg")] });
    expect(await runSyncFeedPost(UID, RID, data, deps(w))).toBe("published");

    const post = w.posts.get(ID);
    expect(post?.authorDisplayName).toBe("Alice B.");
    expect(post?.photoPaths).toEqual([`feed/${ID}_0_v1.jpg`, `feed/${ID}_1_v1.jpg`]);
    expect(post?.photoURLs).toEqual([`https://cdn/feed/${ID}_0_v1.jpg`, `https://cdn/feed/${ID}_1_v1.jpg`]);
    expect(JSON.stringify(post)).not.toMatch(/private thoughts|token=t/);
    expect(JSON.stringify(post)).toMatch(/1 Rustaveli Ave/);
    expect(w.stats.get(UID)).toEqual({ cups: 1, postCount: 1 });
  });

  // 2026-12-16: "Only me" on a record, or "Remove from feed" on a post.
  test("a record marked not to share is taken down, with its photos, and comes back", async () => {
    const w = world();
    const photos = { photoURLs: [photoURL(UID, RID, "photo_1.jpg")] };
    await runSyncFeedPost(UID, RID, recordData(photos), deps(w));
    expect(w.posts.has(ID)).toBe(true);

    expect(await runSyncFeedPost(UID, RID, recordData({ ...photos, share: { enabled: false } }), deps(w))).toBe("removed");
    expect(w.posts.has(ID)).toBe(false);
    expect([...w.files].some((path) => path.startsWith("feed/"))).toBe(false);
    expect(w.stats.get(UID)?.postCount).toBe(0);

    expect(await runSyncFeedPost(UID, RID, recordData(photos), deps(w))).toBe("published");
    expect(w.posts.has(ID)).toBe(true);
  });

  test("a hidden post taken down and shared again comes back hidden", async () => {
    const w = world();
    await runSyncFeedPost(UID, RID, recordData(), deps(w));
    w.posts.set(ID, { ...w.posts.get(ID)!, status: "hidden", hiddenReason: "reports", reportCount: 3 });

    const onlyMe = recordData({ share: { enabled: false } });
    expect(await runSyncFeedPost(UID, RID, onlyMe, deps(w))).toBe("removed");
    expect(w.posts.has(ID)).toBe(false);
    expect(w.marks.get(ID)).toEqual({ authorID: UID, hiddenReason: "reports", reportCount: 3 });

    // As often as they like.
    for (let round = 0; round < 2; round++) {
      expect(await runSyncFeedPost(UID, RID, recordData(), deps(w))).toBe("published");
      expect(w.posts.get(ID)).toMatchObject({ status: "hidden", hiddenReason: "reports", reportCount: 3 });
      expect(w.marks.size).toBe(0);
      await runSyncFeedPost(UID, RID, onlyMe, deps(w));
    }
  });

  test("deleting the record of a hidden post keeps the mark; a visible one leaves none", async () => {
    const w = world();
    await runSyncFeedPost(UID, RID, recordData(), deps(w));
    await runSyncFeedPost(UID, RID, null, deps(w));
    expect(w.marks.size).toBe(0);

    await runSyncFeedPost(UID, RID, recordData(), deps(w));
    w.posts.set(ID, { ...w.posts.get(ID)!, status: "hidden", hiddenReason: "manual" });
    await runSyncFeedPost(UID, RID, null, deps(w));
    expect(w.marks.get(ID)?.hiddenReason).toBe("manual");
  });

  test("a hidden post stays up when its mark cannot be saved", async () => {
    const w = world();
    await runSyncFeedPost(UID, RID, recordData(), deps(w));
    w.posts.set(ID, { ...w.posts.get(ID)!, status: "hidden" });
    const failing: FeedDeps = { ...deps(w), saveHiddenMark: async () => { throw new Error("offline"); } };
    await expect(runSyncFeedPost(UID, RID, null, failing)).rejects.toThrow("offline");
    expect(w.posts.get(ID)?.status).toBe("hidden");
  });

  test("a new record marked not to share never goes out", async () => {
    const w = world();
    expect(await runSyncFeedPost(UID, RID, recordData({ share: { enabled: false } }), deps(w))).toBe("skipped");
    expect(w.posts.has(ID)).toBe(false);
  });

  test("a custom drink carries its name and emoji", async () => {
    const w = world();
    await runSyncFeedPost(UID, RID, recordData({ drinkTypeID: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee" }), deps(w));
    expect(w.posts.get(ID)?.drinkName).toBe("Raf");
    expect(w.posts.get(ID)?.drinkEmoji).toBe("🥛");
  });

  test("an unsafe photo is held back and its copy deleted", async () => {
    const w = world();
    w.unsafe.add("photo_2");
    const data = recordData({ photoURLs: [photoURL(UID, RID, "photo_1.jpg"), photoURL(UID, RID, "photo_2.jpg")] });
    await runSyncFeedPost(UID, RID, data, deps(w));
    expect(w.posts.get(ID)?.photoPaths).toEqual([`feed/${ID}_0_v1.jpg`]);
    expect(w.files.has(`feed/${ID}_1_v1.jpg`)).toBe(false);
  });

  test("when SafeSearch is unavailable the post goes out without photos", async () => {
    const w = world();
    w.visionDown = true;
    await runSyncFeedPost(UID, RID, recordData({ photoURLs: [photoURL(UID, RID, "photo_1.jpg")] }), deps(w));
    expect(w.posts.get(ID)?.photoPaths).toEqual([]);
    expect([...w.files].some((path) => path.startsWith("feed/"))).toBe(false);
  });

  test("someone else's photo URL in a record is never copied", async () => {
    const w = world();
    w.files.add("users/bob/records/x/photo_1.jpg");
    await runSyncFeedPost(UID, RID, recordData({ photoURLs: [photoURL("bob", "x", "photo_1.jpg")] }), deps(w));
    expect(w.posts.get(ID)?.photoPaths).toEqual([]);
  });

  test("an edit updates the post; unchanged photos are not copied again", async () => {
    const w = world();
    const photos = { photoURLs: [photoURL(UID, RID, "photo_1.jpg")] };
    await runSyncFeedPost(UID, RID, recordData(photos), deps(w));
    w.posts.set(ID, { ...w.posts.get(ID)!, status: "hidden" });

    expect(await runSyncFeedPost(UID, RID, recordData({ ...photos, rating: 3 }), deps(w))).toBe("updated");
    const post = w.posts.get(ID);
    expect(post?.rating).toBe(3);
    expect(post?.status).toBe("hidden");
    expect(post?.photoPaths).toEqual([`feed/${ID}_0_v1.jpg`]);
  });

  test("changed photos replace the old copies", async () => {
    const w = world();
    await runSyncFeedPost(UID, RID, recordData({ photoURLs: [photoURL(UID, RID, "photo_1.jpg")] }), deps(w));
    await runSyncFeedPost(UID, RID, recordData({ photoURLs: [photoURL(UID, RID, "photo_2.jpg")] }), deps(w));
    expect(w.posts.get(ID)?.photoPaths).toEqual([`feed/${ID}_0_v2.jpg`]);
    expect(w.files.has(`feed/${ID}_0_v1.jpg`)).toBe(false);
  });

  test("deleting the record deletes the post and its photos", async () => {
    const w = world();
    await runSyncFeedPost(UID, RID, recordData({ photoURLs: [photoURL(UID, RID, "photo_1.jpg")] }), deps(w));
    expect(await runSyncFeedPost(UID, RID, null, deps(w))).toBe("removed");
    expect(w.posts.size).toBe(0);
    expect([...w.files].some((path) => path.startsWith("feed/"))).toBe(false);
    expect(w.stats.get(UID)).toEqual({ cups: 0, postCount: 0 });
  });

  test("non-members and old records produce nothing", async () => {
    const w = world();
    w.profiles.clear();
    expect(await runSyncFeedPost(UID, RID, recordData(), deps(w))).toBe("skipped");
    w.profiles.set(UID, profile({ joinedAt: new Date("2027-01-01T00:00:00Z") }));
    expect(await runSyncFeedPost(UID, RID, recordData(), deps(w))).toBe("skipped");
    expect(w.posts.size).toBe(0);
  });
});

// MARK: - Profile → posts

describe("runSyncAuthorPosts", () => {
  async function seeded(): Promise<World> {
    const w = world();
    await runSyncFeedPost(UID, RID, recordData({ photoURLs: [photoURL(UID, RID, "photo_1.jpg")] }), deps(w));
    const later = "99999999-2222-3333-4444-555555555555";
    await runSyncFeedPost(UID, later, recordData({ createdAt: new Date("2026-12-14T13:00:00Z") }), deps(w));
    return w;
  }

  test("leaving removes every post and photo", async () => {
    const w = await seeded();
    const result = await runSyncAuthorPosts(UID, profile(), null, deps(w));
    expect(result.removed).toBe(2);
    expect(w.posts.size).toBe(0);
    expect([...w.files].some((path) => path.startsWith("feed/"))).toBe(false);
  });

  test("leaving marks the hidden posts it removes", async () => {
    const w = await seeded();
    w.posts.set(ID, { ...w.posts.get(ID)!, status: "hidden", hiddenReason: "reports", reportCount: 3 });
    await runSyncAuthorPosts(UID, profile(), null, deps(w));
    expect([...w.marks.keys()]).toEqual([ID]);
  });

  test("'Remove my posts' removes posts up to the stamp only", async () => {
    const w = await seeded();
    const cleared = profile({ postsClearedAt: new Date("2026-12-14T12:00:00Z") });
    const result = await runSyncAuthorPosts(UID, profile(), cleared, deps(w));
    expect(result.removed).toBe(1);
    expect(w.posts.has(ID)).toBe(false);
    expect(w.posts.size).toBe(1);
    expect(w.stats.get(UID)).toEqual({ cups: 1, postCount: 1 });
  });

  test("a new name or avatar is copied onto every post", async () => {
    const w = await seeded();
    const renamed = profile({ displayName: "Alice C.", avatarURL: "https://a/x.jpg" });
    const result = await runSyncAuthorPosts(UID, profile(), renamed, deps(w));
    expect(result.relabelled).toBe(2);
    expect(w.posts.get(ID)?.authorDisplayName).toBe("Alice C.");
  });

  test("an achievements-only change touches no post", async () => {
    const w = await seeded();
    const result = await runSyncAuthorPosts(UID, profile(), profile(), deps(w));
    expect(result).toEqual({ removed: 0, relabelled: 0 });
    expect(w.relabelled).toEqual([]);
  });
});
