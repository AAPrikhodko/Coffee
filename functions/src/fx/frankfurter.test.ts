import { parseFrankfurter, FrankfurterError } from "./frankfurter.js";

describe("parseFrankfurter", () => {
  const validResponse = {
    amount: 1.0,
    base: "EUR",
    date: "2026-04-26",
    rates: {
      USD: 1.0825,
      GBP: 0.8612,
      RUB: 98.42,
    },
  };

  it("returns a typed snapshot for a well-formed response", () => {
    const result = parseFrankfurter(validResponse);

    expect(result.amount).toBe(1.0);
    expect(result.base).toBe("EUR");
    expect(result.date).toBe("2026-04-26");
    expect(result.rates).toEqual({
      USD: 1.0825,
      GBP: 0.8612,
      RUB: 98.42,
    });
  });

  it("uppercases the base currency for resilience against feed quirks", () => {
    const result = parseFrankfurter({ ...validResponse, base: "eur" });
    expect(result.base).toBe("EUR");
  });

  it("rejects a non-object root", () => {
    expect(() => parseFrankfurter(null)).toThrow(FrankfurterError);
    expect(() => parseFrankfurter("not an object")).toThrow(FrankfurterError);
    expect(() => parseFrankfurter(42)).toThrow(FrankfurterError);
  });

  it("rejects a non-finite amount", () => {
    expect(() => parseFrankfurter({ ...validResponse, amount: NaN })).toThrow(
      /amount/,
    );
    expect(() =>
      parseFrankfurter({ ...validResponse, amount: Infinity }),
    ).toThrow(/amount/);
    expect(() =>
      parseFrankfurter({ ...validResponse, amount: "1.0" }),
    ).toThrow(/amount/);
  });

  it("rejects a non-3-letter base", () => {
    expect(() => parseFrankfurter({ ...validResponse, base: "EU" })).toThrow(
      /base/,
    );
    expect(() => parseFrankfurter({ ...validResponse, base: "EURO" })).toThrow(
      /base/,
    );
    expect(() => parseFrankfurter({ ...validResponse, base: 123 })).toThrow(
      /base/,
    );
  });

  it("rejects non-ISO date strings", () => {
    expect(() =>
      parseFrankfurter({ ...validResponse, date: "26-04-2026" }),
    ).toThrow(/date/);
    expect(() =>
      parseFrankfurter({ ...validResponse, date: "2026/04/26" }),
    ).toThrow(/date/);
    expect(() => parseFrankfurter({ ...validResponse, date: 20260426 })).toThrow(
      /date/,
    );
  });

  it("rejects non-object rates", () => {
    expect(() =>
      parseFrankfurter({ ...validResponse, rates: null }),
    ).toThrow(/rates/);
    expect(() =>
      parseFrankfurter({ ...validResponse, rates: "USD" }),
    ).toThrow(/rates/);
  });

  it("rejects malformed currency codes inside rates", () => {
    expect(() =>
      parseFrankfurter({
        ...validResponse,
        rates: { ...validResponse.rates, usd: 1.0 },
      }),
    ).toThrow(/rates\.usd/);

    expect(() =>
      parseFrankfurter({
        ...validResponse,
        rates: { ...validResponse.rates, "": 1.0 },
      }),
    ).toThrow(/rates\./);
  });

  it("rejects non-positive or non-finite rate values", () => {
    expect(() =>
      parseFrankfurter({
        ...validResponse,
        rates: { ...validResponse.rates, USD: 0 },
      }),
    ).toThrow(/rates\.USD/);

    expect(() =>
      parseFrankfurter({
        ...validResponse,
        rates: { ...validResponse.rates, USD: -1 },
      }),
    ).toThrow(/rates\.USD/);

    expect(() =>
      parseFrankfurter({
        ...validResponse,
        rates: { ...validResponse.rates, USD: NaN },
      }),
    ).toThrow(/rates\.USD/);

    expect(() =>
      parseFrankfurter({
        ...validResponse,
        rates: { ...validResponse.rates, USD: "1.0" },
      }),
    ).toThrow(/rates\.USD/);
  });

  it("attaches a fieldPath to FrankfurterError instances", () => {
    try {
      parseFrankfurter({ ...validResponse, base: "EU" });
      throw new Error("expected FrankfurterError but no error was thrown");
    } catch (error) {
      expect(error).toBeInstanceOf(FrankfurterError);
      const fxError = error as FrankfurterError;
      expect(fxError.kind).toBe("malformed");
      expect(fxError.fieldPath).toBe("base");
    }
  });
});
