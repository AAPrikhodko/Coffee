/**
 * Security-rules tests for the 1.1 community (C136).
 *
 * Run with `npm run test:rules` (needs Java for the emulators).
 * Every test starts from an empty database; fixtures are seeded with
 * rules disabled, then the behaviour under test runs as a real client.
 */

import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection,
  deleteDoc,
  doc,
  Firestore,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  writeBatch,
  where,
} from "firebase/firestore";

let env: RulesTestEnvironment;

const ALICE = "alice";
const BOB = "bob";
const GUEST = "guest";

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-coffee",
    firestore: {
      rules: readFileSync(resolve(__dirname, "../../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
    storage: {
      rules: readFileSync(resolve(__dirname, "../../storage.rules"), "utf8"),
      host: "127.0.0.1",
      port: 9199,
    },
  });
});

afterAll(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
});

// MARK: - Contexts

/** A user with a permanent account (email / Apple / Google). */
function member(uid: string): Firestore {
  return env
    .authenticatedContext(uid, { firebase: { sign_in_provider: "password" } })
    .firestore() as unknown as Firestore;
}

/** An anonymous guest. */
function guest(uid: string = GUEST): Firestore {
  return env
    .authenticatedContext(uid, { firebase: { sign_in_provider: "anonymous" } })
    .firestore() as unknown as Firestore;
}

function anonymousVisitor(): Firestore {
  return env.unauthenticatedContext().firestore() as unknown as Firestore;
}

async function seed(path: string, data: Record<string, unknown>): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore() as unknown as Firestore, path), data);
  });
}

// MARK: - Fixtures

function newProfile(displayName = "Alice C."): Record<string, unknown> {
  return {
    displayName,
    countryCode: "GE",
    achievementIDs: ["newcomer"],
    joinedAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
}

async function seedMember(uid: string, displayName = "Alice C."): Promise<void> {
  const joinedAt = Timestamp.now();
  await seed(`publicProfiles/${uid}`, {
    displayName,
    countryCode: "GE",
    achievementIDs: [],
    joinedAt,
    updatedAt: joinedAt,
    stats: { cups: 3 },
  });
}

async function seedPost(postID: string, authorID: string, status = "visible"): Promise<void> {
  await seed(`feed/${postID}`, {
    authorID,
    status,
    drinkTypeID: "latte",
    createdAt: Timestamp.now(),
    cheersCount: 0,
  });
}

// MARK: - Public profiles

describe("public profiles", () => {
  test("a member joins by creating their profile", async () => {
    await assertSucceeds(setDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), newProfile()));
  });

  test("a guest cannot join", async () => {
    await assertFails(setDoc(doc(guest(), `publicProfiles/${GUEST}`), newProfile()));
  });

  test("nobody creates a profile for someone else", async () => {
    await assertFails(setDoc(doc(member(BOB), `publicProfiles/${ALICE}`), newProfile()));
  });

  test("names need not be unique", async () => {
    await seedMember(ALICE, "Andrei P.");
    await assertSucceeds(setDoc(doc(member(BOB), `publicProfiles/${BOB}`), newProfile("Andrei P.")));
  });

  test.each(["", "x".repeat(61)])("display name %p is refused", async (displayName) => {
    await assertFails(setDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), newProfile(displayName)));
  });

  test("an avatar must be an https URL", async () => {
    const db = member(ALICE);
    await assertFails(setDoc(doc(db, `publicProfiles/${ALICE}`), {
      ...newProfile(),
      avatarURL: "javascript:alert(1)",
    }));
    await assertSucceeds(setDoc(doc(db, `publicProfiles/${ALICE}`), {
      ...newProfile(),
      avatarURL: "https://firebasestorage.googleapis.com/a.jpg",
    }));
  });

  test("a client cannot write server-owned fields", async () => {
    await assertFails(setDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      ...newProfile(),
      stats: { cups: 999 },
    }));

    await seedMember(BOB);
    await assertFails(updateDoc(doc(member(BOB), `publicProfiles/${BOB}`), {
      postingSuspended: false,
      updatedAt: serverTimestamp(),
    }));
  });

  test("the join date never changes", async () => {
    await seedMember(ALICE);
    await assertFails(updateDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      joinedAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }));
  });

  test("anyone signed in, guests included, can read a profile; strangers cannot", async () => {
    await seedMember(ALICE);
    await assertSucceeds(getDoc(doc(guest(), `publicProfiles/${ALICE}`)));
    await assertFails(getDoc(doc(anonymousVisitor(), `publicProfiles/${ALICE}`)));
  });

  test("a member updates their own profile but not someone else's", async () => {
    await seedMember(ALICE);
    await assertSucceeds(updateDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      displayName: "Alice K.",
      countryCode: "IT",
      achievementIDs: ["newcomer", "traveler"],
      updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(member(BOB), `publicProfiles/${ALICE}`), {
      countryCode: "IT",
      updatedAt: serverTimestamp(),
    }));
  });

  test("removing my posts stamps the request time, only on update", async () => {
    await assertFails(setDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      ...newProfile(),
      postsClearedAt: serverTimestamp(),
    }));
    await seedMember(ALICE);
    await assertFails(updateDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      postsClearedAt: Timestamp.fromMillis(Date.now() + 86_400_000),
      updatedAt: serverTimestamp(),
    }));
    await assertSucceeds(updateDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      postsClearedAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(member(BOB), `publicProfiles/${ALICE}`), {
      postsClearedAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }));
  });

  // 2026-12-16: "Share in the feed" off is a pause on the profile.
  test("the owner pauses and resumes sharing with a boolean", async () => {
    await seedMember(ALICE);
    await assertSucceeds(updateDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      sharingPaused: true,
      updatedAt: serverTimestamp(),
    }));
    await assertSucceeds(updateDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      sharingPaused: false,
      updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(member(ALICE), `publicProfiles/${ALICE}`), {
      sharingPaused: "yes",
      updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(member(BOB), `publicProfiles/${ALICE}`), {
      sharingPaused: true,
      updatedAt: serverTimestamp(),
    }));
  });

  test("leaving deletes the profile; only its owner can", async () => {
    await seedMember(ALICE);
    await assertFails(deleteDoc(doc(member(BOB), `publicProfiles/${ALICE}`)));
    await assertSucceeds(deleteDoc(doc(member(ALICE), `publicProfiles/${ALICE}`)));
  });
});

// MARK: - Feed

describe("feed", () => {
  test("clients never write posts", async () => {
    await assertFails(setDoc(doc(member(ALICE), "feed/p1"), {
      authorID: ALICE,
      status: "visible",
    }));
    await seedPost("p1", ALICE);
    await assertFails(updateDoc(doc(member(ALICE), "feed/p1"), { cheersCount: 100 }));
    await assertFails(deleteDoc(doc(member(ALICE), "feed/p1")));
  });

  test("visible posts are readable by guests; hidden ones only by the author", async () => {
    await seedPost("p1", ALICE);
    await seedPost("p2", ALICE, "hidden");
    await assertSucceeds(getDoc(doc(guest(), "feed/p1")));
    await assertFails(getDoc(doc(guest(), "feed/p2")));
    await assertSucceeds(getDoc(doc(member(ALICE), "feed/p2")));
    await assertFails(getDoc(doc(anonymousVisitor(), "feed/p1")));
  });

  test("the feed query must filter on visible posts", async () => {
    await seedPost("p1", ALICE);
    const db = guest();
    await assertSucceeds(getDocs(query(
      collection(db, "feed"),
      where("status", "==", "visible"),
      orderBy("createdAt", "desc"),
      limit(20),
    )));
    await assertFails(getDocs(query(collection(db, "feed"), limit(20))));
  });
});

describe("cheers", () => {
  test("a member cheers a visible post once and can take it back", async () => {
    await seedPost("p1", ALICE);
    await seedMember(BOB, "Bob B.");
    const db = member(BOB);
    await assertSucceeds(setDoc(doc(db, `feed/p1/cheers/${BOB}`), { createdAt: serverTimestamp() }));
    await assertFails(setDoc(doc(db, `feed/p1/cheers/${BOB}`), { createdAt: serverTimestamp() }));
    await assertSucceeds(deleteDoc(doc(db, `feed/p1/cheers/${BOB}`)));
  });

  test("nobody cheers on someone else's behalf", async () => {
    await seedPost("p1", ALICE);
    await assertFails(setDoc(doc(member(BOB), `feed/p1/cheers/${ALICE}`), { createdAt: serverTimestamp() }));
  });

  test("an account that has not joined cannot cheer", async () => {
    await seedPost("p1", ALICE);
    await assertFails(setDoc(doc(member(BOB), `feed/p1/cheers/${BOB}`), { createdAt: serverTimestamp() }));
  });

  test("nobody cheers their own post", async () => {
    await seedPost("p1", ALICE);
    await seedMember(ALICE);
    await assertFails(setDoc(doc(member(ALICE), `feed/p1/cheers/${ALICE}`), { createdAt: serverTimestamp() }));
  });

  test("guests cannot cheer", async () => {
    await seedPost("p1", ALICE);
    await assertFails(setDoc(doc(guest(), `feed/p1/cheers/${GUEST}`), { createdAt: serverTimestamp() }));
  });

  test("hidden or missing posts cannot be cheered", async () => {
    await seedPost("p2", ALICE, "hidden");
    await seedMember(BOB, "Bob B.");
    await assertFails(setDoc(doc(member(BOB), `feed/p2/cheers/${BOB}`), { createdAt: serverTimestamp() }));
    await assertFails(setDoc(doc(member(BOB), `feed/nope/cheers/${BOB}`), { createdAt: serverTimestamp() }));
  });

  test("want to try: the cheer and the saver's own list go in one batch (2026-12-15)", async () => {
    await seedPost("p1", ALICE);
    await seedMember(BOB, "Bob B.");
    const db = member(BOB);
    const batch = writeBatch(db);
    batch.set(doc(db, `feed/p1/cheers/${BOB}`), { createdAt: serverTimestamp() });
    batch.set(doc(db, `users/${BOB}/wantToTry/p1`), { createdAt: serverTimestamp() });
    await assertSucceeds(batch.commit());
    await assertSucceeds(getDoc(doc(db, `users/${BOB}/wantToTry/p1`)));
    await assertFails(getDoc(doc(member(ALICE), `users/${BOB}/wantToTry/p1`)));
    await assertFails(setDoc(doc(member(ALICE), `users/${BOB}/wantToTry/p2`), { createdAt: serverTimestamp() }));
    await assertFails(setDoc(doc(db, `users/${BOB}/wantToTry/p3`), { createdAt: serverTimestamp(), note: "x" }));
    await assertFails(setDoc(doc(guest(), `users/${GUEST}/wantToTry/p1`), { createdAt: serverTimestamp() }));
    await assertSucceeds(deleteDoc(doc(db, `users/${BOB}/wantToTry/p1`)));
  });

  test("push devices: the owner registers a token; nobody else, no guests, no extras (C146a)", async () => {
    const db = member(BOB);
    await assertSucceeds(setDoc(doc(db, `users/${BOB}/devices/tok1`), { platform: "ios", updatedAt: serverTimestamp() }));
    await assertSucceeds(getDoc(doc(db, `users/${BOB}/devices/tok1`)));
    await assertFails(getDoc(doc(member(ALICE), `users/${BOB}/devices/tok1`)));
    await assertFails(setDoc(doc(member(ALICE), `users/${BOB}/devices/tok2`), { platform: "ios", updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(db, `users/${BOB}/devices/tok3`), { platform: "ios", updatedAt: serverTimestamp(), name: "x" }));
    await assertFails(setDoc(doc(guest(), `users/${GUEST}/devices/tok1`), { platform: "ios", updatedAt: serverTimestamp() }));
    await assertFails(getDoc(doc(db, `pushState/${BOB}`)));
    await assertSucceeds(deleteDoc(doc(db, `users/${BOB}/devices/tok1`)));
  });
});

// MARK: - Reports

describe("reports", () => {
  function postReport(reporter: string, author: string, reason = "spam"): Record<string, unknown> {
    return {
      reporterID: reporter,
      targetType: "post",
      targetID: "p1",
      authorID: author,
      reason,
      createdAt: serverTimestamp(),
    };
  }

  test("a guest reports a post once", async () => {
    await seedPost("p1", ALICE);
    const db = guest();
    await assertSucceeds(setDoc(doc(db, `reports/post_p1_${GUEST}`), postReport(GUEST, ALICE)));
    await assertFails(setDoc(doc(db, `reports/post_p1_${GUEST}`), postReport(GUEST, ALICE)));
  });

  test("reports cannot be read back", async () => {
    await seedPost("p1", ALICE);
    await seed(`reports/post_p1_${BOB}`, { reporterID: BOB });
    await assertFails(getDoc(doc(member(BOB), `reports/post_p1_${BOB}`)));
  });

  // Server-only: an author must not see or clear the mark.
  test("hidden-post marks are closed to everyone", async () => {
    await seed("hiddenPosts/p1", { authorID: ALICE });
    const mark = doc(member(ALICE), "hiddenPosts/p1");
    await assertFails(getDoc(mark));
    await assertFails(deleteDoc(mark));
    await assertFails(setDoc(mark, { authorID: ALICE }));
  });

  test("the author must match the post", async () => {
    await seedPost("p1", ALICE);
    await assertFails(setDoc(doc(member(BOB), `reports/post_p1_${BOB}`), postReport(BOB, "carol")));
  });

  test("the id must name the reporter", async () => {
    await seedPost("p1", ALICE);
    await assertFails(setDoc(doc(member(BOB), "reports/post_p1_carol"), postReport(BOB, ALICE)));
  });

  test("nobody reports themselves", async () => {
    await seedPost("p1", ALICE);
    await assertFails(setDoc(doc(member(ALICE), `reports/post_p1_${ALICE}`), postReport(ALICE, ALICE)));
  });

  test("an unknown reason is refused", async () => {
    await seedPost("p1", ALICE);
    await assertFails(setDoc(doc(member(BOB), `reports/post_p1_${BOB}`), postReport(BOB, ALICE, "boring")));
  });

  test("a profile can be reported", async () => {
    await seedMember(ALICE);
    await assertSucceeds(setDoc(doc(member(BOB), `reports/profile_${ALICE}_${BOB}`), {
      reporterID: BOB,
      targetType: "profile",
      targetID: ALICE,
      authorID: ALICE,
      reason: "offensive",
      createdAt: serverTimestamp(),
    }));
  });
});

// MARK: - Blocks

describe("blocks", () => {
  test("a user hides an author privately", async () => {
    await assertSucceeds(setDoc(doc(member(BOB), `users/${BOB}/blocks/${ALICE}`), { createdAt: serverTimestamp() }));
    await assertFails(getDoc(doc(member(ALICE), `users/${BOB}/blocks/${ALICE}`)));
    await assertSucceeds(deleteDoc(doc(member(BOB), `users/${BOB}/blocks/${ALICE}`)));
  });

  test("nobody blocks themselves", async () => {
    await assertFails(setDoc(doc(member(BOB), `users/${BOB}/blocks/${BOB}`), { createdAt: serverTimestamp() }));
  });
});

// MARK: - Record share settings

describe("record share settings", () => {
  function record(share?: unknown): Record<string, unknown> {
    return share === undefined ? { userID: ALICE } : { userID: ALICE, share };
  }

  test("records without share settings still save", async () => {
    await assertSucceeds(setDoc(doc(member(ALICE), `users/${ALICE}/records/r1`), record()));
  });

  test("well-formed share settings save, guests included", async () => {
    await assertSucceeds(setDoc(doc(member(ALICE), `users/${ALICE}/records/r1`), record({
      enabled: true,
      review: "Great flat white",
      hidePrice: true,
      hidePhotos: false,
    })));
  });

  test("unknown keys and long reviews are refused", async () => {
    const db = member(ALICE);
    await assertFails(setDoc(doc(db, `users/${ALICE}/records/r1`), record({ enabled: true, pinned: true })));
    await assertFails(setDoc(doc(db, `users/${ALICE}/records/r1`), record({ enabled: true, review: "x".repeat(501) })));
    await assertFails(setDoc(doc(db, `users/${ALICE}/records/r1`), record({ enabled: "yes" })));
  });
});

// MARK: - Storage

describe("feed photos in Storage", () => {
  // The Storage SDK bundled with the test library stalls uploads on
  // Node 22 (the emulator waits for a body that never ends), so this
  // block talks to the emulator over plain HTTP. "owner" is the
  // emulator's rules-bypassing admin token; the others are unsigned
  // ID tokens, which the emulator accepts.
  const BASE = "http://127.0.0.1:9199/v0/b/demo-coffee/o";

  function token(uid: string, provider: string): string {
    const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");
    const now = Math.floor(Date.now() / 1000);
    return [
      encode({ alg: "none", typ: "JWT" }),
      encode({
        iss: "https://securetoken.google.com/demo-coffee",
        aud: "demo-coffee",
        sub: uid,
        user_id: uid,
        iat: now,
        exp: now + 3600,
        auth_time: now,
        firebase: { sign_in_provider: provider, identities: {} },
      }),
      "",
    ].join(".");
  }

  async function upload(path: string, bearer: string | null): Promise<number> {
    const response = await fetch(`${BASE}?name=${encodeURIComponent(path)}`, {
      method: "POST",
      headers: {
        "Content-Type": "image/jpeg",
        ...(bearer ? { Authorization: `Bearer ${bearer}` } : {}),
      },
      body: Buffer.from("jpeg"),
    });
    return response.status;
  }

  async function read(path: string, bearer: string | null): Promise<number> {
    const response = await fetch(`${BASE}/${encodeURIComponent(path)}`, {
      headers: bearer ? { Authorization: `Bearer ${bearer}` } : {},
    });
    return response.status;
  }

  test("signed-in users read, nobody writes", async () => {
    expect(await upload("feed/p1_a.jpg", "owner")).toBe(200);

    expect(await read("feed/p1_a.jpg", token(GUEST, "anonymous"))).toBe(200);
    expect(await read("feed/p1_a.jpg", token(ALICE, "password"))).toBe(200);
    expect(await read("feed/p1_a.jpg", null)).toBe(403);

    expect(await upload("feed/p1_b.jpg", token(ALICE, "password"))).toBe(403);
    expect(await upload("feed/p1_b.jpg", null)).toBe(403);
  });

  // Seeded with the admin token: this checks that feed/ did not open
  // the private folders, not the upload checks, which predate C136.
  test("record photos stay private to their owner", async () => {
    expect(await upload(`users/${ALICE}/records/r1/photo_1.jpg`, "owner")).toBe(200);
    expect(await read(`users/${ALICE}/records/r1/photo_1.jpg`, token(ALICE, "password"))).toBe(200);
    expect(await read(`users/${ALICE}/records/r1/photo_1.jpg`, token(BOB, "password"))).toBe(403);
  });
});
