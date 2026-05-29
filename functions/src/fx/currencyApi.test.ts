import {
  ACTIVE_FIAT_CURRENCIES,
  CurrencyApiError,
  parseCurrencyApiResponse,
} from "./currencyApi.js";

describe("parseCurrencyApiResponse", () => {
  // Trimmed down to a representative slice of what jsDelivr actually
  // serves — full response is ~250 keys, this exercises the relevant
  // edge cases (active fiat / crypto / metal / deprecated / base
  // self-reference / lower-cased keys).
  const validResponse = {
    date: "2026-05-29",
    eur: {
      eur: 1,                  // base self-reference (drop)
      usd: 1.1639045,
      gbp: 0.86634435,
      rub: 82.478791,           // ← the whole point of C89
      jpy: 185.47757646,
      btc: 0.00001592,         // crypto (drop)
      eth: 0.00058314886,      // crypto (drop)
      xau: 0.00025844779,      // gold (drop)
      xag: 0.015395044,        // silver (drop)
      dem: 1.95583,            // pre-EUR (drop)
      frf: 6.55957,            // pre-EUR (drop)
      itl: 1936.27000011,      // pre-EUR (drop)
      hrk: 7.5345,             // deprecated 2023 (drop)
      byr: 22816.604116,       // revalued duplicate (drop, keep BYN)
      ggp: 0.86634435,         // Crown-dependency (drop)
    },
  };

  it("returns a normalised snapshot for a well-formed response", () => {
    const result = parseCurrencyApiResponse(validResponse, "EUR");

    expect(result.amount).toBe(1.0);
    expect(result.base).toBe("EUR");
    expect(result.date).toBe("2026-05-29");
  });

  it("filters out crypto / precious metals / deprecated codes", () => {
    const result = parseCurrencyApiResponse(validResponse, "EUR");
    const codes = Object.keys(result.rates).sort();

    // Kept: active ISO 4217 fiat
    expect(codes).toContain("USD");
    expect(codes).toContain("GBP");
    expect(codes).toContain("RUB");
    expect(codes).toContain("JPY");

    // Dropped: crypto, metals, pre-EUR, revalued duplicates,
    // Crown-dependencies, deprecated.
    expect(codes).not.toContain("BTC");
    expect(codes).not.toContain("ETH");
    expect(codes).not.toContain("XAU");
    expect(codes).not.toContain("XAG");
    expect(codes).not.toContain("DEM");
    expect(codes).not.toContain("FRF");
    expect(codes).not.toContain("ITL");
    expect(codes).not.toContain("HRK");
    expect(codes).not.toContain("BYR");
    expect(codes).not.toContain("GGP");
  });

  it("drops the base self-reference (eur:1) — iOS handles base specially", () => {
    const result = parseCurrencyApiResponse(validResponse, "EUR");
    expect(result.rates).not.toHaveProperty("EUR");
  });

  it("uppercases all rate keys so they match Firestore's ISO 4217 convention", () => {
    const result = parseCurrencyApiResponse(validResponse, "EUR");
    for (const code of Object.keys(result.rates)) {
      expect(code).toBe(code.toUpperCase());
      expect(code).toMatch(/^[A-Z]{3}$/);
    }
  });

  it("uppercases the base for resilience against feed quirks", () => {
    const result = parseCurrencyApiResponse(validResponse, "eur");
    expect(result.base).toBe("EUR");
  });

  it("works with USD as base (forward-compat for a future swap)", () => {
    const usdResponse = {
      date: "2026-05-29",
      usd: { eur: 0.86, gbp: 0.74, rub: 70.85, btc: 0.00001 },
    };
    const result = parseCurrencyApiResponse(usdResponse, "USD");
    expect(result.base).toBe("USD");
    expect(result.rates).toEqual({ EUR: 0.86, GBP: 0.74, RUB: 70.85 });
    expect(result.rates).not.toHaveProperty("BTC");
  });

  // MARK: - Error paths

  it("rejects a non-object root", () => {
    expect(() => parseCurrencyApiResponse(null, "EUR")).toThrow(CurrencyApiError);
    expect(() => parseCurrencyApiResponse("not an object", "EUR")).toThrow(CurrencyApiError);
    expect(() => parseCurrencyApiResponse(42, "EUR")).toThrow(CurrencyApiError);
  });

  it("rejects when the date field is missing or wrong shape", () => {
    expect(() => parseCurrencyApiResponse({ eur: { usd: 1 } }, "EUR")).toThrow(/date/);
    expect(() =>
      parseCurrencyApiResponse({ date: "2026/05/29", eur: { usd: 1 } }, "EUR"),
    ).toThrow(/date/);
    expect(() =>
      parseCurrencyApiResponse({ date: 20260529, eur: { usd: 1 } }, "EUR"),
    ).toThrow(/date/);
  });

  it("rejects when the rates sub-object for the base is missing", () => {
    expect(() =>
      parseCurrencyApiResponse({ date: "2026-05-29", usd: { eur: 0.86 } }, "EUR"),
    ).toThrow(/eur/);
  });

  it("rejects negative or zero rates", () => {
    expect(() =>
      parseCurrencyApiResponse(
        { date: "2026-05-29", eur: { usd: -1.0825, gbp: 0.86 } },
        "EUR",
      ),
    ).toThrow(/eur\.usd/);
    expect(() =>
      parseCurrencyApiResponse(
        { date: "2026-05-29", eur: { usd: 0, gbp: 0.86 } },
        "EUR",
      ),
    ).toThrow(/eur\.usd/);
  });

  it("rejects non-finite rates", () => {
    expect(() =>
      parseCurrencyApiResponse(
        { date: "2026-05-29", eur: { usd: NaN, gbp: 0.86 } },
        "EUR",
      ),
    ).toThrow(/eur\.usd/);
    expect(() =>
      parseCurrencyApiResponse(
        { date: "2026-05-29", eur: { usd: Infinity, gbp: 0.86 } },
        "EUR",
      ),
    ).toThrow(/eur\.usd/);
  });

  it("rejects when filtering leaves no fiat rates at all", () => {
    // Only crypto + metals — all denylisted → empty rates → throw.
    expect(() =>
      parseCurrencyApiResponse(
        { date: "2026-05-29", eur: { btc: 0.00001, xau: 0.00025 } },
        "EUR",
      ),
    ).toThrow(/no active ISO 4217 fiat rates/);
  });

  it("ignores codes that are not 3-letter ISO 4217 (silently skips)", () => {
    // Long codes (1inch, busd, ada — well, ada IS 3 letters but not
    // in the allowlist; "1inch" is the one with non-letter chars).
    // Allowlist filtering handles all of these uniformly: the parser
    // doesn't throw on them, just drops them.
    const result = parseCurrencyApiResponse(
      {
        date: "2026-05-29",
        eur: {
          usd: 1.16,
          "1inch": 13.7,
          aave: 0.014,
          gbp: 0.86,
        },
      },
      "EUR",
    );
    expect(Object.keys(result.rates).sort()).toEqual(["GBP", "USD"]);
  });
});

describe("ACTIVE_FIAT_CURRENCIES", () => {
  it("includes the iOS popular-currency picks", () => {
    // Mirrors `CurrencyCatalog.popularCodes` on the iOS side — every
    // popular code MUST be in the allowlist or the picker will land
    // on a currency that has no live rate.
    const popular = ["USD", "EUR", "GBP", "JPY", "CNY", "RUB", "CHF", "CAD", "AUD", "INR"];
    for (const code of popular) {
      expect(ACTIVE_FIAT_CURRENCIES.has(code)).toBe(true);
    }
  });

  it("excludes precious metals", () => {
    for (const code of ["XAU", "XAG", "XPT", "XPD"]) {
      expect(ACTIVE_FIAT_CURRENCIES.has(code)).toBe(false);
    }
  });

  it("excludes pre-EUR deprecated currencies", () => {
    for (const code of ["DEM", "FRF", "ITL", "ESP", "NLG", "ATS", "BEF", "GRD"]) {
      expect(ACTIVE_FIAT_CURRENCIES.has(code)).toBe(false);
    }
  });

  it("excludes Crown-dependency variants pegged to GBP", () => {
    for (const code of ["GGP", "IMP", "JEP"]) {
      expect(ACTIVE_FIAT_CURRENCIES.has(code)).toBe(false);
    }
  });
});
