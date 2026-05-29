/**
 * fawazahmed0/exchange-api client.
 *
 * Free, no-key, daily-updated FX provider hosted on jsDelivr CDN
 * (primary) and Cloudflare Pages (fallback). Picked over Frankfurter
 * because it includes RUB (the ECB stopped publishing RUB after
 * March 2022 and Frankfurter inherits that gap) plus 100+ other
 * currencies the ECB doesn't cover. Closes Phase 8.5 task #20 — see
 * `docs/phase-status.md` C89 entry for the trade-off discussion vs
 * exchangerate.host (which now requires a paid `access_key` for
 * non-USD bases) and CBR.ru (RU-specific, complicates merge logic).
 *
 * Endpoints:
 *   - https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/{base}.json
 *   - https://latest.currency-api.pages.dev/v1/currencies/{base}.json (fallback)
 *
 * Both serve the same content from the same upstream; we hit the
 * jsDelivr CDN first and fall back to Cloudflare Pages on any
 * network-class failure (DNS, TLS, non-2xx, timeout, abort).
 *
 * Response shape:
 *
 *   {
 *     "date": "2026-05-29",
 *     "eur": {
 *       "usd": 1.1639045,
 *       "rub": 82.478791,
 *       "btc": 0.00001592,    // ← we filter these out
 *       ...
 *     }
 *   }
 *
 * The provider returns ~250 codes including crypto, precious metals,
 * and deprecated pre-EUR fiat (DEM, FRF, etc). We allowlist active
 * ISO 4217 fiat only — see `ACTIVE_FIAT_CURRENCIES` below — to keep
 * the Firestore document tight (~5 KB instead of ~30 KB) and prevent
 * surprise BTC rates leaking into the iOS price-conversion math.
 *
 * Errors:
 *   - `CurrencyApiError.network` — fetch threw or response was non-2xx
 *     for both primary AND fallback URLs.
 *   - `CurrencyApiError.malformed` — body parsed as JSON but didn't
 *     match the expected shape. Includes the offending field path.
 *
 * The shape returned by `parseCurrencyApiResponse` is intentionally
 * compatible with the legacy `FrankfurterLatestResponse` interface
 * (same field names, same semantics) so the snapshot mapper in
 * `snapshot.ts` doesn't care which provider produced the data.
 */

const PRIMARY_URL = (base: string): string =>
  `https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/${base.toLowerCase()}.json`;

const FALLBACK_URL = (base: string): string =>
  `https://latest.currency-api.pages.dev/v1/currencies/${base.toLowerCase()}.json`;

const REQUEST_TIMEOUT_MS = 10_000;

/** Default base — kept on EUR for continuity with historic Firestore docs. */
export const DEFAULT_BASE = "EUR";

/**
 * ISO 4217 active fiat currencies (~155 codes as of 2026).
 *
 * Curated to match what's actually transactional today; excludes:
 *   - precious metals (XAU, XAG, XPT, XPD, XAUT)
 *   - crypto (BTC, ETH, BNB, ADA, SOL, XRP, …)
 *   - financial-only codes (XBA-XBD, XSU, XTS, XUA, XDR)
 *   - deprecated pre-EUR currencies (ATS, BEF, DEM, FRF, GRD, IEP,
 *     ITL, LUF, NLG, PTE, ESP, FIM, MTL, CYP, SIT, SKK, EEK, LTL, LVL)
 *   - revalued currency duplicates (BYR superseded by BYN, MZM by MZN,
 *     ROL by RON, TMM by TMT, VEB/VEF by VES/VED, AZM by AZN, GHC by
 *     GHS, ZWD/ZWR superseded by ZWG, SLL by SLE)
 *   - Crown-dependency variants pegged 1:1 to GBP (GGP, IMP, JEP)
 *   - HRK (Croatian kuna — replaced by EUR Jan 2023; still in feed
 *     for historical lookup but no longer transactional)
 *
 * If a niche currency is missing here, add it to the set; the filter
 * is a denylist-of-noise rather than a strict whitelist of what users
 * may pick on the iOS picker (which uses `Locale.Currency.isoCurrencies`
 * and accepts anything ISO 4217). Missing rates fall back to "no
 * conversion available" on the client, which is the safe behaviour.
 */
export const ACTIVE_FIAT_CURRENCIES: ReadonlySet<string> = new Set([
  "AED", "AFN", "ALL", "AMD", "ANG", "AOA", "ARS", "AUD", "AWG", "AZN",
  "BAM", "BBD", "BDT", "BGN", "BHD", "BIF", "BMD", "BND", "BOB", "BRL",
  "BSD", "BTN", "BWP", "BYN", "BZD",
  "CAD", "CDF", "CHF", "CLP", "CNH", "CNY", "COP", "CRC", "CUC", "CUP",
  "CVE", "CZK",
  "DJF", "DKK", "DOP", "DZD",
  "EGP", "ERN", "ETB", "EUR",
  "FJD", "FKP",
  "GBP", "GEL", "GHS", "GIP", "GMD", "GNF", "GTQ", "GYD",
  "HKD", "HNL", "HTG", "HUF",
  "IDR", "ILS", "INR", "IQD", "IRR", "ISK",
  "JMD", "JOD", "JPY",
  "KES", "KGS", "KHR", "KMF", "KPW", "KRW", "KWD", "KYD", "KZT",
  "LAK", "LBP", "LKR", "LRD", "LSL", "LYD",
  "MAD", "MDL", "MGA", "MKD", "MMK", "MNT", "MOP", "MRU", "MUR", "MVR",
  "MWK", "MXN", "MYR", "MZN",
  "NAD", "NGN", "NIO", "NOK", "NPR", "NZD",
  "OMR",
  "PAB", "PEN", "PGK", "PHP", "PKR", "PLN", "PYG",
  "QAR",
  "RON", "RSD", "RUB", "RWF",
  "SAR", "SBD", "SCR", "SDG", "SEK", "SGD", "SHP", "SLE", "SOS", "SRD",
  "SSP", "STN", "SYP", "SZL",
  "THB", "TJS", "TMT", "TND", "TOP", "TRY", "TTD", "TWD", "TZS",
  "UAH", "UGX", "USD", "UYU", "UZS",
  "VED", "VES", "VND", "VUV",
  "WST",
  "XAF", "XCD", "XCG", "XOF", "XPF",
  "YER",
  "ZAR", "ZMW", "ZWG",
]);

/**
 * Normalised shape consumed by `snapshot.ts`.
 *
 * Fields chosen to match the legacy `FrankfurterLatestResponse`
 * interface 1:1 — `snapshot.buildFXSnapshotDocument` is provider-
 * agnostic by virtue of only reading these four fields.
 */
export interface CurrencyApiResponse {
  /** Always `1.0`; carried through from the Frankfurter shape so the
   *  snapshot mapper signature doesn't have to change. */
  readonly amount: number;
  /** ISO 4217 base currency, uppercased. */
  readonly base: string;
  /** ISO date (`YYYY-MM-DD`) the rates apply to. Always present at
   *  the response root. */
  readonly date: string;
  /** Currency code → numeric rate against the base. Keys are upper-
   *  cased and filtered to `ACTIVE_FIAT_CURRENCIES`. The base itself
   *  is dropped (1.0 rate is implicit and the iOS `FXSnapshot.rate(for:)`
   *  helper short-circuits the base case). */
  readonly rates: Readonly<Record<string, number>>;
}

export class CurrencyApiError extends Error {
  public constructor(
    public readonly kind: "network" | "malformed",
    message: string,
    public readonly status?: number,
    public readonly fieldPath?: string,
  ) {
    super(message);
    this.name = "CurrencyApiError";
  }
}

/**
 * Pure parser. Extracts the rates block, filters to active ISO 4217
 * fiat, uppercases keys, and drops the base self-reference (e.g.
 * `eur: 1` when base is EUR). Exposed for unit tests.
 *
 * @param raw   Parsed JSON body from upstream.
 * @param base  Base currency we requested. Used to look up the rates
 *              sub-object (always lowercased in the response) and as
 *              the `base` field of the returned shape.
 */
export function parseCurrencyApiResponse(
  raw: unknown,
  base: string,
): CurrencyApiResponse {
  if (typeof raw !== "object" || raw === null) {
    throw new CurrencyApiError(
      "malformed",
      "expected JSON object at root",
      undefined,
      "$",
    );
  }
  const obj = raw as Record<string, unknown>;

  const date = obj["date"];
  if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date)) {
    throw new CurrencyApiError(
      "malformed",
      `expected ISO date string at "date", got ${JSON.stringify(date)}`,
      undefined,
      "date",
    );
  }

  const baseLower = base.toLowerCase();
  const ratesRaw = obj[baseLower];
  if (typeof ratesRaw !== "object" || ratesRaw === null) {
    throw new CurrencyApiError(
      "malformed",
      `expected rates object at "${baseLower}"`,
      undefined,
      baseLower,
    );
  }

  const baseUpper = base.toUpperCase();
  const rates: Record<string, number> = {};
  for (const [code, value] of Object.entries(ratesRaw)) {
    const upper = code.toUpperCase();
    // Drop the base self-reference (always 1.0); iOS handles base
    // specially in `FXSnapshot.rate(for:)`.
    if (upper === baseUpper) continue;
    if (!ACTIVE_FIAT_CURRENCIES.has(upper)) continue;
    if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) {
      throw new CurrencyApiError(
        "malformed",
        `expected positive finite number at "${baseLower}.${code}", got ${JSON.stringify(value)}`,
        undefined,
        `${baseLower}.${code}`,
      );
    }
    rates[upper] = value;
  }

  if (Object.keys(rates).length === 0) {
    throw new CurrencyApiError(
      "malformed",
      "no active ISO 4217 fiat rates found in response",
      undefined,
      baseLower,
    );
  }

  return {
    amount: 1.0,
    base: baseUpper,
    date,
    rates,
  };
}

/** Function signature suitable for dependency injection in tests. */
export type CurrencyApiFetcher = () => Promise<CurrencyApiResponse>;

/**
 * Default production fetcher. Tries the jsDelivr CDN first; on any
 * network-class failure (non-2xx, timeout, DNS, TLS), falls back to
 * the Cloudflare Pages mirror. Both serve identical content from the
 * same upstream so fallback is transparent to the caller.
 *
 * The 10s per-attempt timeout (= 20s worst case across both endpoints)
 * is well below Cloud Functions' 60s default, leaving headroom for
 * downstream Firestore writes.
 *
 * Malformed-response errors are NOT retried via fallback — the same
 * source feeds both endpoints, so a malformed body would just
 * malform again. Surfaced immediately for error reporting.
 */
export async function fetchCurrencyApiLatest(
  base: string = DEFAULT_BASE,
): Promise<CurrencyApiResponse> {
  const failures: string[] = [];

  for (const url of [PRIMARY_URL(base), FALLBACK_URL(base)]) {
    try {
      return await fetchAndParse(url, base);
    } catch (error) {
      if (error instanceof CurrencyApiError && error.kind === "network") {
        failures.push(`${url}: ${error.message}`);
        continue;
      }
      throw error;
    }
  }

  throw new CurrencyApiError(
    "network",
    `all currency-api endpoints failed: ${failures.join("; ")}`,
  );
}

async function fetchAndParse(
  url: string,
  base: string,
): Promise<CurrencyApiResponse> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);

  let response: Response;
  try {
    response = await fetch(url, {
      method: "GET",
      headers: { "User-Agent": "coffee-functions/0.1 (+geolocoffee)" },
      signal: controller.signal,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    throw new CurrencyApiError("network", `fetch failed: ${message}`);
  } finally {
    clearTimeout(timer);
  }

  if (!response.ok) {
    throw new CurrencyApiError(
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
    throw new CurrencyApiError("network", `invalid JSON in response: ${message}`);
  }

  return parseCurrencyApiResponse(body, base);
}
