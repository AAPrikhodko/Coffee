import {
  GUEST_INACTIVITY_MS,
  isGuest,
  lastActiveAtMs,
  runGuestReaper,
  shouldReap,
  type GuestCandidate,
  type GuestReaperDeps,
} from "./reapGuests.js";

jest.mock("firebase-functions", () => ({
  logger: { error: jest.fn(), info: jest.fn(), warn: jest.fn() },
}));

const NOW = Date.parse("2026-09-06T00:00:00Z");
const DAY = 24 * 60 * 60 * 1000;

function candidate(overrides: Partial<GuestCandidate> = {}): GuestCandidate {
  return {
    uid: "guest_1",
    providerCount: 0,
    hasEmail: false,
    hasPhoneNumber: false,
    createdAtMs: NOW - 400 * DAY,
    lastSignInAtMs: NOW - 400 * DAY,
    lastRefreshAtMs: NOW - 400 * DAY,
    ...overrides,
  };
}

interface Harness {
  readonly deps: GuestReaperDeps;
  readonly erased: string[];
  readonly authDeleted: string[];
}

function makeHarness(options: {
  pages: readonly (readonly GuestCandidate[])[];
  failEraseFor?: readonly string[];
  failAuthDeleteFor?: readonly string[];
}): Harness {
  const erased: string[] = [];
  const authDeleted: string[] = [];
  const failErase = new Set(options.failEraseFor ?? []);
  const failAuth = new Set(options.failAuthDeleteFor ?? []);

  return {
    erased,
    authDeleted,
    deps: {
      now: () => NOW,
      listUsers: async (pageToken) => {
        const index = pageToken === undefined ? 0 : Number(pageToken);
        const users = options.pages[index] ?? [];
        const hasMore = index + 1 < options.pages.length;
        return {
          users,
          nextPageToken: hasMore ? String(index + 1) : undefined,
        };
      },
      eraseUserData: async (uid) => {
        if (failErase.has(uid)) throw new Error(`erase failed: ${uid}`);
        erased.push(uid);
      },
      deleteAuthUser: async (uid) => {
        if (failAuth.has(uid)) throw new Error(`auth delete failed: ${uid}`);
        authDeleted.push(uid);
      },
    },
  };
}

describe("isGuest", () => {
  it("accepts an account with no way to sign back in", () => {
    expect(isGuest(candidate())).toBe(true);
  });

  it("rejects an upgraded account on any one of the three signals", () => {
    expect(isGuest(candidate({ providerCount: 1 }))).toBe(false);
    expect(isGuest(candidate({ hasEmail: true }))).toBe(false);
    expect(isGuest(candidate({ hasPhoneNumber: true }))).toBe(false);
  });
});

describe("lastActiveAtMs", () => {
  it("prefers the token refresh, which is the only field that tracks use", () => {
    const user = candidate({
      createdAtMs: NOW - 400 * DAY,
      lastSignInAtMs: NOW - 400 * DAY,
      lastRefreshAtMs: NOW - 2 * DAY,
    });
    expect(lastActiveAtMs(user)).toBe(NOW - 2 * DAY);
  });

  it("falls back through sign-in to creation", () => {
    expect(
      lastActiveAtMs(candidate({ lastRefreshAtMs: null, lastSignInAtMs: NOW - 5 * DAY })),
    ).toBe(NOW - 5 * DAY);
    expect(
      lastActiveAtMs(
        candidate({
          lastRefreshAtMs: null,
          lastSignInAtMs: null,
          createdAtMs: NOW - 9 * DAY,
        }),
      ),
    ).toBe(NOW - 9 * DAY);
  });

  it("reports nothing when every timestamp is missing", () => {
    expect(
      lastActiveAtMs(
        candidate({ lastRefreshAtMs: null, lastSignInAtMs: null, createdAtMs: null }),
      ),
    ).toBeNull();
  });
});

describe("shouldReap", () => {
  it("spares a guest who is still using the app", () => {
    // The whole reason we read lastRefreshTime: this account was made
    // over a year ago but was open yesterday.
    const user = candidate({
      createdAtMs: NOW - 500 * DAY,
      lastSignInAtMs: NOW - 500 * DAY,
      lastRefreshAtMs: NOW - DAY,
    });
    expect(shouldReap(user, NOW)).toBe(false);
  });

  it("takes a guest silent for a year", () => {
    expect(shouldReap(candidate({ lastRefreshAtMs: NOW - 366 * DAY }), NOW)).toBe(true);
  });

  it("spares a guest one day short of the threshold", () => {
    expect(shouldReap(candidate({ lastRefreshAtMs: NOW - 364 * DAY }), NOW)).toBe(false);
  });

  it("treats the threshold itself as due", () => {
    expect(
      shouldReap(candidate({ lastRefreshAtMs: NOW - GUEST_INACTIVITY_MS }), NOW),
    ).toBe(true);
  });

  it("never touches an upgraded account, however long it has been idle", () => {
    const abandoned = candidate({
      providerCount: 1,
      hasEmail: true,
      lastRefreshAtMs: NOW - 5000 * DAY,
    });
    expect(shouldReap(abandoned, NOW)).toBe(false);
  });

  it("spares an account with no usable timestamp", () => {
    // A missing field must not read as "idle since the epoch". The two
    // possible mistakes are not symmetric.
    const unknown = candidate({
      createdAtMs: null,
      lastSignInAtMs: null,
      lastRefreshAtMs: null,
    });
    expect(shouldReap(unknown, NOW)).toBe(false);
  });
});

describe("runGuestReaper", () => {
  it("erases the data before dropping the Auth record", async () => {
    // Reversed, a failure would strand records whose owner no longer
    // exists — invisible to the client and to every sweeper we have.
    const order: string[] = [];
    const result = await runGuestReaper({
      now: () => NOW,
      listUsers: async () => ({ users: [candidate({ uid: "g1" })] }),
      eraseUserData: async (uid) => {
        order.push(`erase:${uid}`);
      },
      deleteAuthUser: async (uid) => {
        order.push(`auth:${uid}`);
      },
    });

    expect(order).toEqual(["erase:g1", "auth:g1"]);
    expect(result.reaped).toBe(1);
  });

  it("leaves the Auth record alone when the data will not erase", async () => {
    const harness = makeHarness({
      pages: [[candidate({ uid: "g1" }), candidate({ uid: "g2" })]],
      failEraseFor: ["g1"],
    });

    const result = await runGuestReaper(harness.deps);

    expect(harness.authDeleted).toEqual(["g2"]);
    expect(result.failed).toBe(1);
    expect(result.reaped).toBe(1);
  });

  it("keeps going after a failure so one bad account does not stall the sweep", async () => {
    const harness = makeHarness({
      pages: [
        [
          candidate({ uid: "g1" }),
          candidate({ uid: "g2" }),
          candidate({ uid: "g3" }),
        ],
      ],
      failAuthDeleteFor: ["g2"],
    });

    const result = await runGuestReaper(harness.deps);

    expect(harness.authDeleted).toEqual(["g1", "g3"]);
    expect(result).toMatchObject({ scanned: 3, reaped: 2, failed: 1 });
  });

  it("walks every page", async () => {
    const harness = makeHarness({
      pages: [
        [candidate({ uid: "g1" })],
        [candidate({ uid: "g2" })],
        [candidate({ uid: "g3" })],
      ],
    });

    const result = await runGuestReaper(harness.deps);

    expect(result.scanned).toBe(3);
    expect(harness.authDeleted).toEqual(["g1", "g2", "g3"]);
  });

  it("counts active guests and upgraded accounts without touching them", async () => {
    const harness = makeHarness({
      pages: [
        [
          candidate({ uid: "abandoned" }),
          candidate({ uid: "active", lastRefreshAtMs: NOW - DAY }),
          candidate({ uid: "upgraded", providerCount: 1, hasEmail: true }),
        ],
      ],
    });

    const result = await runGuestReaper(harness.deps);

    expect(result).toMatchObject({
      scanned: 3,
      guests: 2,
      eligible: 1,
      reaped: 1,
    });
    expect(harness.authDeleted).toEqual(["abandoned"]);
  });

  it("stops at the per-run ceiling instead of emptying the project", async () => {
    const many = Array.from({ length: 10 }, (_, i) =>
      candidate({ uid: `g${i}` }),
    );
    const harness = makeHarness({ pages: [many, many] });

    const result = await runGuestReaper(harness.deps, { maxReaped: 4 });

    expect(result.reaped).toBe(4);
    expect(result.capped).toBe(true);
    expect(harness.authDeleted).toHaveLength(4);
  });

  it("destroys nothing on a dry run but still reports the tally", async () => {
    const harness = makeHarness({
      pages: [
        [
          candidate({ uid: "g1" }),
          candidate({ uid: "g2" }),
          candidate({ uid: "active", lastRefreshAtMs: NOW - DAY }),
        ],
      ],
    });

    const result = await runGuestReaper(harness.deps, { dryRun: true });

    expect(result).toMatchObject({
      guests: 3,
      eligible: 2,
      reaped: 0,
      dryRun: true,
    });
    expect(harness.erased).toEqual([]);
    expect(harness.authDeleted).toEqual([]);
  });

  it("counts guests judged without a refresh timestamp", async () => {
    // The one assumption unit tests cannot check is whether Auth
    // populates lastRefreshTime at all. If it never does, every guest
    // is judged on their creation date instead, and a year-old account
    // in daily use gets reaped. The tally is how a dry run surfaces it.
    const harness = makeHarness({
      pages: [
        [
          candidate({ uid: "g1", lastRefreshAtMs: null }),
          candidate({ uid: "g2", lastRefreshAtMs: null }),
          candidate({ uid: "g3" }),
          candidate({ uid: "named", providerCount: 1, lastRefreshAtMs: null }),
        ],
      ],
    });

    const result = await runGuestReaper(harness.deps, { dryRun: true });

    expect(result.guests).toBe(3);
    expect(result.guestsWithoutRefreshTime).toBe(2);
  });

  it("is a no-op on an empty project", async () => {
    const harness = makeHarness({ pages: [[]] });

    const result = await runGuestReaper(harness.deps);

    expect(result).toMatchObject({ scanned: 0, guests: 0, reaped: 0, failed: 0 });
  });

  it("honours a custom idle window", async () => {
    const harness = makeHarness({
      pages: [[candidate({ uid: "g1", lastRefreshAtMs: NOW - 40 * DAY })]],
    });

    expect((await runGuestReaper(harness.deps)).reaped).toBe(0);
    expect(
      (await runGuestReaper(harness.deps, { maxIdleMs: 30 * DAY })).reaped,
    ).toBe(1);
  });
});
