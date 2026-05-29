import { Timestamp } from "firebase-admin/firestore";

import type { CurrencyApiResponse } from "./currencyApi.js";
import {
  buildFXSnapshotDocument,
  formatRate,
  FX_SOURCE_ID,
} from "./snapshot.js";

describe("formatRate", () => {
  it("renders a typical decimal rate verbatim", () => {
    expect(formatRate(1.0825)).toBe("1.0825");
    expect(formatRate(98.42)).toBe("98.42");
    expect(formatRate(0.00067)).toBe("0.00067");
  });

  it("strips trailing zeros via Number.toString", () => {
    expect(formatRate(1.5)).toBe("1.5");
    expect(formatRate(2.0)).toBe("2");
  });

  it("rejects non-finite values", () => {
    expect(() => formatRate(NaN)).toThrow(/non-finite/);
    expect(() => formatRate(Infinity)).toThrow(/non-finite/);
    expect(() => formatRate(-Infinity)).toThrow(/non-finite/);
  });

  it("rejects non-positive values", () => {
    expect(() => formatRate(0)).toThrow(/non-positive/);
    expect(() => formatRate(-0.5)).toThrow(/non-positive/);
  });

  it("rejects values that round-trip through exponent notation", () => {
    expect(() => formatRate(1e-7)).toThrow(/exponent notation/);
    expect(() => formatRate(1.5e21)).toThrow(/exponent notation/);
  });
});

describe("buildFXSnapshotDocument", () => {
  const fetchedAt = new Date("2026-04-26T16:05:00.000Z");

  const response: CurrencyApiResponse = {
    amount: 1.0,
    base: "EUR",
    date: "2026-04-26",
    rates: {
      USD: 1.0825,
      GBP: 0.8612,
      RUB: 98.42,
    },
  };

  it("copies date and base verbatim from upstream", () => {
    const doc = buildFXSnapshotDocument(response, fetchedAt);
    expect(doc.date).toBe("2026-04-26");
    expect(doc.base).toBe("EUR");
  });

  it("attributes the source so future migrations can audit historic data", () => {
    const doc = buildFXSnapshotDocument(response, fetchedAt);
    expect(doc.source).toBe(FX_SOURCE_ID);
    // C89: source switched from "frankfurter.dev" to "currency-api".
    // Historic docs (April-May 2026) keep the old attribution; new
    // writes carry this value.
    expect(doc.source).toBe("currency-api");
  });

  it("encodes fetchedAt as a Firestore Timestamp matching the input clock", () => {
    const doc = buildFXSnapshotDocument(response, fetchedAt);
    expect(doc.fetchedAt).toBeInstanceOf(Timestamp);
    expect(doc.fetchedAt.toMillis()).toBe(fetchedAt.getTime());
  });

  it("converts every rate to a fixed-precision decimal string", () => {
    const doc = buildFXSnapshotDocument(response, fetchedAt);
    expect(doc.rates).toEqual({
      USD: "1.0825",
      GBP: "0.8612",
      RUB: "98.42",
    });
  });

  it("preserves all rates in the upstream response", () => {
    const doc = buildFXSnapshotDocument(response, fetchedAt);
    expect(Object.keys(doc.rates).sort()).toEqual(["GBP", "RUB", "USD"]);
  });

  it("copes with an empty rates object", () => {
    const empty: CurrencyApiResponse = { ...response, rates: {} };
    const doc = buildFXSnapshotDocument(empty, fetchedAt);
    expect(doc.rates).toEqual({});
  });
});
