import {
  FrankfurterError,
  type FrankfurterLatestResponse,
} from "./frankfurter.js";
import { runFXRefresh, type FXRefreshDeps } from "./refresh.js";

const FIXED_NOW = new Date("2026-04-26T16:05:00.000Z");

const response: FrankfurterLatestResponse = {
  amount: 1.0,
  base: "EUR",
  date: "2026-04-26",
  rates: { USD: 1.0825, GBP: 0.8612, RUB: 98.42 },
};

interface CapturedWrite {
  documentId: string;
  data: Record<string, unknown>;
}

function makeDeps(
  overrides: Partial<FXRefreshDeps> = {},
): { deps: FXRefreshDeps; writes: CapturedWrite[] } {
  const writes: CapturedWrite[] = [];
  const deps: FXRefreshDeps = {
    fetchLatest: async () => response,
    now: () => FIXED_NOW,
    writeSnapshot: async (documentId, data) => {
      writes.push({ documentId, data });
    },
    ...overrides,
  };
  return { deps, writes };
}

describe("runFXRefresh", () => {
  it("writes a document keyed by the upstream date", async () => {
    const { deps, writes } = makeDeps();

    const result = await runFXRefresh(deps);

    expect(result).toBe("2026-04-26");
    expect(writes).toHaveLength(1);
    expect(writes[0]?.documentId).toBe("2026-04-26");
  });

  it("persists the full snapshot shape that iOS expects", async () => {
    const { deps, writes } = makeDeps();

    await runFXRefresh(deps);

    const data = writes[0]?.data;
    expect(data).toMatchObject({
      date: "2026-04-26",
      base: "EUR",
      source: "frankfurter.dev",
      rates: { USD: "1.0825", GBP: "0.8612", RUB: "98.42" },
    });
    expect(data?.["fetchedAt"]).toBeDefined();
  });

  it("uses the upstream date — not the local clock — as document id", async () => {
    const { deps, writes } = makeDeps({
      fetchLatest: async () => ({ ...response, date: "2026-04-24" }),
      now: () => new Date("2026-04-26T16:05:00.000Z"),
    });

    await runFXRefresh(deps);

    expect(writes[0]?.documentId).toBe("2026-04-24");
    expect(writes[0]?.data["date"]).toBe("2026-04-24");
  });

  it("swallows network errors so Cloud Scheduler doesn't burn quota retrying", async () => {
    const { deps, writes } = makeDeps({
      fetchLatest: async () => {
        throw new FrankfurterError("network", "ECONNRESET", 503);
      },
    });

    const result = await runFXRefresh(deps);

    expect(result).toBeNull();
    expect(writes).toHaveLength(0);
  });

  it("surfaces malformed-response errors so they trigger a retry and alert", async () => {
    const { deps } = makeDeps({
      fetchLatest: async () => {
        throw new FrankfurterError("malformed", "missing rates", undefined, "rates");
      },
    });

    await expect(runFXRefresh(deps)).rejects.toThrow(FrankfurterError);
  });

  it("propagates Firestore write failures so the platform retries", async () => {
    const { deps } = makeDeps({
      writeSnapshot: async () => {
        throw new Error("PERMISSION_DENIED");
      },
    });

    await expect(runFXRefresh(deps)).rejects.toThrow("PERMISSION_DENIED");
  });
});
