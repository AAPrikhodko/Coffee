import {
  runUserDeleted,
  userStoragePrefix,
  type UserDeletedDeps,
} from "./deleteUserData.js";

jest.mock("firebase-functions", () => ({
  logger: { error: jest.fn(), info: jest.fn(), warn: jest.fn() },
}));

interface Harness {
  readonly deps: UserDeletedDeps;
  readonly deletedPaths: string[];
  readonly firestoreDeletions: string[];
}

function makeHarness(options: {
  files?: readonly string[];
  failFirestore?: Error;
  failDeleteFor?: readonly string[];
}): Harness {
  const deletedPaths: string[] = [];
  const firestoreDeletions: string[] = [];
  const files = options.files ?? [];
  const failDeleteFor = new Set(options.failDeleteFor ?? []);

  return {
    deletedPaths,
    firestoreDeletions,
    deps: {
      deleteFirestoreTree: async (uid) => {
        if (options.failFirestore !== undefined) throw options.failFirestore;
        firestoreDeletions.push(uid);
      },
      listFiles: async (prefix) => files.filter((f) => f.startsWith(prefix)),
      deleteFile: async (path) => {
        if (failDeleteFor.has(path)) throw new Error(`boom: ${path}`);
        deletedPaths.push(path);
      },
    },
  };
}

describe("userStoragePrefix", () => {
  it("scopes to the whole user tree, not just records", () => {
    expect(userStoragePrefix("abc")).toBe("users/abc/");
  });
});

describe("runUserDeleted", () => {
  it("removes the Firestore tree and every blob the user owns", async () => {
    const harness = makeHarness({
      files: [
        "users/u1/records/r1/photo_0.jpg",
        "users/u1/records/r1/photo_1.jpg",
        "users/u1/records/r2/photo_0.jpg",
      ],
    });

    const result = await runUserDeleted("u1", harness.deps);

    expect(harness.firestoreDeletions).toEqual(["u1"]);
    expect(result).toEqual({ blobsDeleted: 3, blobsAttempted: 3 });
    expect(harness.deletedPaths).toHaveLength(3);
  });

  it("leaves other users untouched", async () => {
    const harness = makeHarness({
      files: [
        "users/u1/records/r1/photo_0.jpg",
        "users/u2/records/r9/photo_0.jpg",
      ],
    });

    await runUserDeleted("u1", harness.deps);

    expect(harness.deletedPaths).toEqual(["users/u1/records/r1/photo_0.jpg"]);
  });

  it("succeeds for a user who never uploaded a photo", async () => {
    const harness = makeHarness({ files: [] });

    const result = await runUserDeleted("u1", harness.deps);

    expect(result).toEqual({ blobsDeleted: 0, blobsAttempted: 0 });
    expect(harness.firestoreDeletions).toEqual(["u1"]);
  });

  it("keeps sweeping after one blob fails so the rest still go", async () => {
    const harness = makeHarness({
      files: [
        "users/u1/records/r1/photo_0.jpg",
        "users/u1/records/r1/photo_1.jpg",
        "users/u1/records/r2/photo_0.jpg",
      ],
      failDeleteFor: ["users/u1/records/r1/photo_1.jpg"],
    });

    const result = await runUserDeleted("u1", harness.deps);

    expect(result).toEqual({ blobsDeleted: 2, blobsAttempted: 3 });
    expect(harness.deletedPaths).toEqual([
      "users/u1/records/r1/photo_0.jpg",
      "users/u1/records/r2/photo_0.jpg",
    ]);
  });

  it("still sweeps Storage when the Firestore cascade fails", async () => {
    const harness = makeHarness({
      files: ["users/u1/records/r1/photo_0.jpg"],
      failFirestore: new Error("firestore unavailable"),
    });

    await expect(runUserDeleted("u1", harness.deps)).rejects.toThrow(
      "firestore unavailable",
    );
    // The blobs must not be held hostage by the Firestore outage:
    // the reaper only recognises orphans, and these still have a
    // parent document until the retry succeeds.
    expect(harness.deletedPaths).toEqual(["users/u1/records/r1/photo_0.jpg"]);
  });
});

describe("runUserDeleted with the community step (C145)", () => {
  test("erases community traces before the user tree", async () => {
    const order: string[] = [];
    await runUserDeleted("u1", {
      eraseCommunity: async () => { order.push("community"); },
      deleteFirestoreTree: async () => { order.push("tree"); },
      listFiles: async () => [],
      deleteFile: async () => {},
    });
    expect(order).toEqual(["community", "tree"]);
  });

  test("a failed community step still deletes the tree, then rethrows", async () => {
    const order: string[] = [];
    await expect(runUserDeleted("u1", {
      eraseCommunity: async () => { throw new Error("community down"); },
      deleteFirestoreTree: async () => { order.push("tree"); },
      listFiles: async () => ["users/u1/a.jpg"],
      deleteFile: async (path) => { order.push(path); },
    })).rejects.toThrow("community down");
    expect(order).toEqual(["tree", "users/u1/a.jpg"]);
  });
});
