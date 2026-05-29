/**
 * Maps an upstream FX response into the Firestore document we
 * persist at `/fx/{date}`. Pure function, no I/O — suitable for
 * unit tests in isolation.
 *
 * Document layout:
 *
 *   {
 *     date:       "2026-04-26",          // string, == doc id
 *     base:       "EUR",                  // string, ISO 4217
 *     fetchedAt:  Timestamp,              // server-side write time
 *     source:     "currency-api",         // attribution (C89: was
 *                                         //   "frankfurter.dev")
 *     rates:      { "USD": "1.0825", ... } // map<string, string>
 *   }
 *
 * Why rates are stored as **strings**:
 *
 *   Firestore's native number type is IEEE-754 double. The provider
 *   gives us up to 8-decimal-precision values like `1.16390450` —
 *   which round-trip through double cleanly today, but as soon as
 *   the iOS client uses these for `Money.multiplied(by:)` we need
 *   to parse them back into `Decimal`. Going via string skips two
 *   double-precision conversions and matches how `Record.price.amount`
 *   is stored. Consistent shape, no precision drift.
 *
 * **C89 provider swap:** the input shape is exactly the legacy
 * `FrankfurterLatestResponse` (date / base / rates / amount) — that
 * structural compatibility is intentional and the new
 * `CurrencyApiResponse` mirrors it field-for-field, so this mapper
 * needed only an import + source-id rename.
 */

import { Timestamp } from "firebase-admin/firestore";

import type { CurrencyApiResponse } from "./currencyApi.js";

/**
 * Source attribution recorded on every snapshot.
 *
 * Historic docs in Firestore (written before C89, ~April-May 2026)
 * carry `"frankfurter.dev"` and remain valid — readers don't filter
 * on `source`. Renamed to `"currency-api"` going forward (the npm
 * package + CDN slug for `@fawazahmed0/currency-api`).
 */
export const FX_SOURCE_ID = "currency-api" as const;

/**
 * Plain shape of the Firestore `/fx/{date}` document. Every property
 * is non-optional — the writer is responsible for filling all of
 * them. Reader-side optionality is enforced by the iOS mapper, not
 * here.
 */
export interface FXSnapshotDocument {
  readonly date: string;
  readonly base: string;
  readonly fetchedAt: Timestamp;
  readonly source: string;
  readonly rates: Readonly<Record<string, string>>;
}

/**
 * Build a Firestore document from the upstream response.
 *
 * @param response  Parsed currency-api response (see
 *                  `currencyApi.parseCurrencyApiResponse`).
 * @param fetchedAt Wall-clock instant the data was retrieved from
 *                  upstream. Provided as a parameter (rather than
 *                  computed via `Timestamp.now()` inline) so tests
 *                  get deterministic output and we can backfill
 *                  historic snapshots if ever needed.
 */
export function buildFXSnapshotDocument(
  response: CurrencyApiResponse,
  fetchedAt: Date,
): FXSnapshotDocument {
  const rates: Record<string, string> = {};

  for (const [code, value] of Object.entries(response.rates)) {
    rates[code] = formatRate(value);
  }

  return {
    date: response.date,
    base: response.base,
    fetchedAt: Timestamp.fromDate(fetchedAt),
    source: FX_SOURCE_ID,
    rates,
  };
}

/**
 * Format a numeric rate as a fixed-precision decimal string.
 *
 * `@fawazahmed0/currency-api` publishes rates with up to 8 decimal
 * places (e.g. `1.16390450`, `0.00001592`). We pass them through
 * `Number.prototype.toString()` which already collapses trailing
 * zeros and avoids scientific notation for the magnitudes we deal
 * with — but we normalize a couple of edge cases to keep the
 * on-disk format predictable for the iOS Decimal parser:
 *
 *   - Negative zero (`-0`) → `"0"`.
 *   - Exponent notation (only ever happens for absurd magnitudes
 *     iOS doesn't expect from a foreign-exchange feed) → throw.
 *     Failing loudly here is better than writing `1e-7` and having
 *     the client choke a day later.
 */
export function formatRate(value: number): string {
  if (!Number.isFinite(value)) {
    throw new Error(`non-finite FX rate: ${value}`);
  }
  if (value <= 0) {
    throw new Error(`non-positive FX rate: ${value}`);
  }
  const str = Object.is(value, -0) ? "0" : value.toString();
  if (str.includes("e") || str.includes("E")) {
    throw new Error(`FX rate produced exponent notation, refusing: ${str}`);
  }
  return str;
}
