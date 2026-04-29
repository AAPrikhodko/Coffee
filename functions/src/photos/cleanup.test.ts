import {
  runRecordDeleted,
  runOrphanReaper,
  type CleanupDeps,
  type ReaperDeps,
} from "./cleanup.js";

// MARK: - Test fakes

interface FakeBucket {
  files: Map<string, true>;
  deleteAttempts: string[];
  /** Paths whose `deleteFile` should throw. */
  failOn?: Set<string>;
}

function makeBucket(initial: string[] = []): FakeBucket {
  return {
    files: new Map(initial.map((path) => [path, true] as const)),
    deleteAttempts: [],
  };
}

function cleanupDeps(bucket: FakeBucket): CleanupDeps {
  return {
    listFiles: async (prefix) =>
      [...bucket.files.keys()].filter((p) => p.startsWith(prefix)),
    deleteFile: async (path) => {
      bucket.deleteAttempts.push(path);
      if (bucket.failOn?.has(path)) {
        throw new Error(`storage hiccup on ${path}`);
      }
      bucket.files.delete(path);
    },
  };
}

function reaperDeps(
  bucket: FakeBucket,
  existingRecordIDs: ReadonlySet<string>,
): ReaperDeps {
  return {
    ...cleanupDeps(bucket),
    recordExists: async (uid, recordID) =>
      existingRecordIDs.has(`${uid}|${recordID}`),
  };
}

// MARK: - runRecordDeleted

describe("runRecordDeleted", () => {
  it("deletes every blob under the record's prefix", async () => {
    const bucket = makeBucket([
      "users/u1/records/r1/photo_0.jpg",
      "users/u1/records/r1/photo_1.jpg",
      // unrelated record — must remain untouched
      "users/u1/records/r2/photo_0.jpg",
      // unrelated user
      "users/u2/records/r1/photo_0.jpg",
    ]);

    const result = await runRecordDeleted("u1", "r1", cleanupDeps(bucket));

    expect(result).toEqual({ deletedCount: 2, attempted: 2 });
    expect([...bucket.files.keys()].sort()).toEqual([
      "users/u1/records/r2/photo_0.jpg",
      "users/u2/records/r1/photo_0.jpg",
    ]);
  });

  it("is a no-op when no blobs exist (idempotent on re-fire)", async () => {
    const bucket = makeBucket([]);

    const result = await runRecordDeleted("u1", "missing", cleanupDeps(bucket));

    expect(result).toEqual({ deletedCount: 0, attempted: 0 });
    expect(bucket.deleteAttempts).toEqual([]);
  });

  it("continues after individual delete failures so partial damage doesn't block the rest", async () => {
    const bucket = makeBucket([
      "users/u1/records/r1/photo_0.jpg",
      "users/u1/records/r1/photo_1.jpg",
      "users/u1/records/r1/photo_2.jpg",
    ]);
    bucket.failOn = new Set(["users/u1/records/r1/photo_1.jpg"]);

    const result = await runRecordDeleted("u1", "r1", cleanupDeps(bucket));

    expect(result).toEqual({ deletedCount: 2, attempted: 3 });
    // The successful two are gone, the failing one remains.
    expect([...bucket.files.keys()]).toEqual([
      "users/u1/records/r1/photo_1.jpg",
    ]);
  });
});

// MARK: - runOrphanReaper

describe("runOrphanReaper", () => {
  it("deletes blobs whose parent record doc is missing", async () => {
    const bucket = makeBucket([
      "users/u1/records/alive/photo_0.jpg",
      "users/u1/records/alive/photo_1.jpg",
      "users/u1/records/orphan/photo_0.jpg",
      "users/u2/records/alsoOrphan/photo_0.jpg",
    ]);
    const existing = new Set<string>(["u1|alive"]);

    const result = await runOrphanReaper(reaperDeps(bucket, existing));

    expect(result).toEqual({
      recordsScanned: 3,
      orphansFound: 2,
      blobsDeleted: 2,
    });
    expect([...bucket.files.keys()].sort()).toEqual([
      "users/u1/records/alive/photo_0.jpg",
      "users/u1/records/alive/photo_1.jpg",
    ]);
  });

  it("groups multiple photos per record into a single existence check", async () => {
    const bucket = makeBucket([
      "users/u1/records/r1/photo_0.jpg",
      "users/u1/records/r1/photo_1.jpg",
      "users/u1/records/r1/photo_2.jpg",
    ]);
    let existsCalls = 0;
    const deps: ReaperDeps = {
      ...cleanupDeps(bucket),
      recordExists: async () => {
        existsCalls += 1;
        return false;
      },
    };

    const result = await runOrphanReaper(deps);

    expect(existsCalls).toBe(1);
    expect(result.blobsDeleted).toBe(3);
    expect(result.orphansFound).toBe(1);
  });

  it("skips paths that don't match the record-photo layout", async () => {
    const bucket = makeBucket([
      // Future feature might use users/{uid}/avatars/...; the
      // reaper must NOT touch anything outside the records space.
      "users/u1/avatars/profile.jpg",
      "users/u1/records/r1/photo_0.jpg",
      "marketing/banner.jpg",
    ]);
    const existing = new Set<string>(["u1|r1"]);

    const result = await runOrphanReaper(reaperDeps(bucket, existing));

    // Only the one record was scanned — and it exists, so no
    // deletions. The non-record paths are silently ignored.
    expect(result).toEqual({
      recordsScanned: 1,
      orphansFound: 0,
      blobsDeleted: 0,
    });
    expect(bucket.deleteAttempts).toEqual([]);
    expect(bucket.files.size).toBe(3);
  });

  it("survives Storage delete failures and reports accurately", async () => {
    const bucket = makeBucket([
      "users/u1/records/orphan1/photo_0.jpg",
      "users/u1/records/orphan2/photo_0.jpg",
    ]);
    bucket.failOn = new Set(["users/u1/records/orphan1/photo_0.jpg"]);
    const existing = new Set<string>();

    const result = await runOrphanReaper(reaperDeps(bucket, existing));

    expect(result).toEqual({
      recordsScanned: 2,
      orphansFound: 2,
      // Only the second orphan got deleted successfully.
      blobsDeleted: 1,
    });
    expect([...bucket.files.keys()]).toEqual([
      "users/u1/records/orphan1/photo_0.jpg",
    ]);
  });

  it("returns zeros for an empty bucket", async () => {
    const bucket = makeBucket([]);

    const result = await runOrphanReaper(reaperDeps(bucket, new Set()));

    expect(result).toEqual({
      recordsScanned: 0,
      orphansFound: 0,
      blobsDeleted: 0,
    });
  });
});
