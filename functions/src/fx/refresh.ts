/**
 * Daily FX snapshot refresh.
 *
 * Runs once a day at 16:00 UTC and idempotently upserts a document
 * at `/fx/{date}` (where `date` comes from the upstream response,
 * not from the local clock — same banking-day rates can re-publish
 * across multiple weekend runs without overwriting historic docs).
 *
 * **C89 provider swap:** previously hit Frankfurter (no RUB after
 * the ECB stopped publishing it post-2022). Now hits
 * `@fawazahmed0/currency-api` via jsDelivr CDN with a Cloudflare
 * Pages fallback — free, no API key, includes RUB + 100+ other
 * currencies. The 16:00 UTC schedule is kept since the new feed
 * publishes EOD around 00:05 GMT and we want the previous business
 * day's rates well-settled before our fetch.
 *
 * Failure policy:
 *
 *   - Network/upstream errors (both primary AND fallback failed)
 *     → `error`-level log, function exits successfully. Cloud
 *     Scheduler will run again tomorrow; we don't want exponential
 *     retries chewing through quota for a daily job.
 *   - Programmer errors (malformed response, write failure) →
 *     re-thrown so they surface in error reporting and trigger one
 *     retry.
 *
 * Manual invocation: in the Firebase console `Functions` page or
 * via `firebase functions:shell` for emulator runs.
 */

import { logger } from "firebase-functions";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { getFirestore } from "firebase-admin/firestore";

import {
  fetchCurrencyApiLatest,
  CurrencyApiError,
  type CurrencyApiFetcher,
} from "./currencyApi.js";
import { buildFXSnapshotDocument } from "./snapshot.js";

const FX_COLLECTION = "fx";

/**
 * Runtime contract for `runFXRefresh`. Extracted so unit tests can
 * inject a stub fetcher and a fake clock without spinning up the
 * Firebase Admin SDK.
 */
export interface FXRefreshDeps {
  readonly fetchLatest: CurrencyApiFetcher;
  readonly now: () => Date;
  readonly writeSnapshot: (
    documentId: string,
    data: Record<string, unknown>,
  ) => Promise<void>;
}

/**
 * Pure orchestration. Returns the document id that was written, or
 * `null` when the upstream call failed in a way we want to swallow
 * (Cloud Scheduler will retry tomorrow).
 */
export async function runFXRefresh(deps: FXRefreshDeps): Promise<string | null> {
  let response;
  try {
    response = await deps.fetchLatest();
  } catch (error) {
    if (error instanceof CurrencyApiError && error.kind === "network") {
      logger.error("currency-api network failure, skipping today's snapshot", {
        message: error.message,
        status: error.status,
      });
      return null;
    }
    throw error;
  }

  const doc = buildFXSnapshotDocument(response, deps.now());
  await deps.writeSnapshot(doc.date, {
    date: doc.date,
    base: doc.base,
    fetchedAt: doc.fetchedAt,
    source: doc.source,
    rates: doc.rates,
  });

  logger.info("fx snapshot written", {
    date: doc.date,
    base: doc.base,
    rateCount: Object.keys(doc.rates).length,
  });
  return doc.date;
}

/**
 * Production trigger. The schedule is expressed in UTC; we choose
 * 16:00 UTC because:
 *
 *   - The new `currency-api` feed publishes EOD around 00:05 GMT
 *     for the previous day; 16:00 UTC catches the latest data well
 *     after settlement and gives the CDN time to propagate.
 *   - Cloud Scheduler in `us-central1` is the cheapest region and
 *     covers our use case fine.
 *
 * Concurrency capped at 1: even if a previous run hasn't finished,
 * starting a second is pointless — both would write the same doc.
 */
export const fxRefresh = onSchedule(
  {
    schedule: "0 16 * * *",
    timeZone: "UTC",
    timeoutSeconds: 60,
    memory: "256MiB",
    retryCount: 1,
    region: "us-central1",
  },
  async () => {
    await runFXRefresh({
      fetchLatest: fetchCurrencyApiLatest,
      now: () => new Date(),
      writeSnapshot: async (documentId, data) => {
        await getFirestore().collection(FX_COLLECTION).doc(documentId).set(data);
      },
    });
  },
);
