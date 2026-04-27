/**
 * Frankfurter API client.
 *
 * Frankfurter (https://frankfurter.dev) is a free, no-key wrapper
 * around European Central Bank reference rates. It publishes one
 * snapshot per banking day, around 16:00 CET. Out-of-band days
 * (weekends, ECB holidays) silently return the previous banking
 * day's rates — `date` in the response indicates the actual date
 * the rates apply to.
 *
 * We split this module into a pure parser and a thin fetcher so
 * tests don't need network. The fetcher itself is only ~10 lines
 * and uses the global `fetch` available in Node.js 20.
 *
 * Errors:
 *   - `FrankfurterError.network` — fetch threw or response was
 *     non-2xx. Includes status when available.
 *   - `FrankfurterError.malformed` — body parsed as JSON but didn't
 *     match the expected shape. Includes the offending field path.
 *
 * We deliberately don't depend on a runtime validator like Zod
 * here: the response is small (~1 KB), the schema is stable, and
 * one extra dependency on a Cloud Function bumps cold-start time
 * by ~50ms.
 */

/** Shape of a successful Frankfurter `/latest` response. */
export interface FrankfurterLatestResponse {
  /** Always 1.0 when no `amount` query param is sent. */
  readonly amount: number;
  /** ISO 4217 base currency. We always request implicit EUR. */
  readonly base: string;
  /** ISO date (`YYYY-MM-DD`) the rates apply to. */
  readonly date: string;
  /**
   * Currency code → rate against the base. Numeric values straight
   * from Frankfurter's JSON. We convert to strings later, in the
   * snapshot mapper, to preserve precision when written to Firestore.
   */
  readonly rates: Readonly<Record<string, number>>;
}

export class FrankfurterError extends Error {
  public constructor(
    public readonly kind: "network" | "malformed",
    message: string,
    public readonly status?: number,
    public readonly fieldPath?: string,
  ) {
    super(message);
    this.name = "FrankfurterError";
  }
}

/**
 * Pure parser for Frankfurter responses. Does not touch the network.
 * Exposed for unit tests.
 */
export function parseFrankfurter(raw: unknown): FrankfurterLatestResponse {
  if (typeof raw !== "object" || raw === null) {
    throw new FrankfurterError(
      "malformed",
      "expected JSON object at root",
      undefined,
      "$",
    );
  }
  const obj = raw as Record<string, unknown>;

  const amount = obj["amount"];
  if (typeof amount !== "number" || !Number.isFinite(amount)) {
    throw new FrankfurterError(
      "malformed",
      `expected finite number at "amount", got ${typeof amount}`,
      undefined,
      "amount",
    );
  }

  const base = obj["base"];
  if (typeof base !== "string" || base.length !== 3) {
    throw new FrankfurterError(
      "malformed",
      `expected 3-letter ISO 4217 string at "base", got ${JSON.stringify(base)}`,
      undefined,
      "base",
    );
  }

  const date = obj["date"];
  if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date)) {
    throw new FrankfurterError(
      "malformed",
      `expected ISO date string at "date", got ${JSON.stringify(date)}`,
      undefined,
      "date",
    );
  }

  const ratesRaw = obj["rates"];
  if (typeof ratesRaw !== "object" || ratesRaw === null) {
    throw new FrankfurterError(
      "malformed",
      "expected object at \"rates\"",
      undefined,
      "rates",
    );
  }
  const rates: Record<string, number> = {};
  for (const [code, value] of Object.entries(ratesRaw)) {
    if (!/^[A-Z]{3}$/.test(code)) {
      throw new FrankfurterError(
        "malformed",
        `non-ISO currency code at "rates.${code}"`,
        undefined,
        `rates.${code}`,
      );
    }
    if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) {
      throw new FrankfurterError(
        "malformed",
        `expected positive finite number at "rates.${code}", got ${JSON.stringify(value)}`,
        undefined,
        `rates.${code}`,
      );
    }
    rates[code] = value;
  }

  return {
    amount,
    base: base.toUpperCase(),
    date,
    rates,
  };
}

/** Function signature suitable for dependency injection in tests. */
export type FrankfurterFetcher = () => Promise<FrankfurterLatestResponse>;

/**
 * Default production fetcher. Hits Frankfurter's `/latest` endpoint
 * with a sane timeout and surfaces errors via `FrankfurterError`.
 *
 * The 10 s timeout is well above Frankfurter's typical ~200 ms
 * response and well below Cloud Functions v2's default 60 s
 * function timeout, leaving headroom for Firestore writes.
 */
export async function fetchFrankfurterLatest(): Promise<FrankfurterLatestResponse> {
  const url = "https://api.frankfurter.dev/v1/latest";
  const controller = new AbortController();
  const timeoutMs = 10_000;
  const timer = setTimeout(() => controller.abort(), timeoutMs);

  let response: Response;
  try {
    response = await fetch(url, {
      method: "GET",
      headers: { "User-Agent": "coffee-functions/0.1 (+geolocoffee)" },
      signal: controller.signal,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    throw new FrankfurterError("network", `fetch failed: ${message}`);
  } finally {
    clearTimeout(timer);
  }

  if (!response.ok) {
    throw new FrankfurterError(
      "network",
      `non-2xx response: ${response.status} ${response.statusText}`,
      response.status,
    );
  }

  let body: unknown;
  try {
    body = await response.json();
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    throw new FrankfurterError("network", `invalid JSON in response: ${message}`);
  }

  return parseFrankfurter(body);
}
