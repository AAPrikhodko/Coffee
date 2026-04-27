/**
 * Daily FX snapshot refresh.
 *
 * Runs once a day at 16:00 UTC, after the European Central Bank
 * has published its daily reference rates (~16:00 CET). Pulls the
 * latest rates from Frankfurter and idempotently upserts the
 * document at `/fx/{date}` (where `date` comes from the upstream
 * response, not from the local clock — that's what makes weekend
 * runs no-ops rather than overwrites of Friday with Friday again).
 *
 * Failure policy:
 *
 *   - Network/upstream errors → `error`-level log, function exits
 *     successfully. Cloud Scheduler will run again tomorrow; we
 *     don't want exponential retries chewing through quota for a
 *     daily job.
 *   - Programmer errors (malformed response, write failure) → re-thrown
 *     so they show up in error reporting and trigger one retry.
 *
 * Manual invocation: in the Firebase console `Functions` page or
 * via `firebase functions:shell` for emulator runs.
 */

import { logger } from "firebase-functions";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { getFirestore } from "firebase-admin/firestore";

import {
  fetchFrankfurterLatest,
  FrankfurterError,
  type FrankfurterFetcher,
} from "./frankfurter.js";
import { buildFXSnapshotDocument } from "./snapshot.js";

const FX_COLLECTION = "fx";

/**
 * Runtime contract for `runFXRefresh`. Extracted so unit tests can
 * inject a stub fetcher and a fake clock without spinning up the
 * Firebase Admin SDK.
 */
export interface FXRefreshDeps {
  readonly fetchLatest: FrankfurterFetcher;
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
    if (error instanceof FrankfurterError && error.kind === "network") {
      logger.error("frankfurter network failure, skipping today's snapshot", {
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
 *   - ECB publishes around 16:00 CET (= 14:00 / 15:00 UTC depending
 *     on DST). 16:00 UTC gives us a 1–2 hour buffer.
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
      fetchLatest: fetchFrankfurterLatest,
      now: () => new Date(),
      writeSnapshot: async (documentId, data) => {
        await getFirestore().collection(FX_COLLECTION).doc(documentId).set(data);
      },
    });
  },
);
