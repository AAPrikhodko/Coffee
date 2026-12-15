/**
 * Cloud Functions entry point.
 *
 * Each function lives in its own module under `src/` and is
 * re-exported here. Firebase deploys whatever this file exports as
 * a top-level binding, so adding a new function is always:
 *
 *   1. Implement it in `src/<feature>/<name>.ts`.
 *   2. Re-export from this file.
 *   3. `npm run build && firebase deploy --only functions:<name>`.
 *
 * Keeping all wiring in one place means `firebase functions:list`
 * matches what's in source — no orphaned deployments.
 *
 * Firebase Admin SDK is initialised here once. Every function
 * imports the shared `firestore`/`auth` references rather than
 * re-initialising on its own — saves cold-start time and keeps the
 * connection pool unified.
 */

import { initializeApp } from "firebase-admin/app";

initializeApp();

export {
  recordDeleted,
  storagePhotoOrphanReaper,
} from "./photos/cleanup.js";

export { userDeleted } from "./account/deleteUserData.js";
export { guestAccountReaper } from "./account/reapGuests.js";
export { syncAuthorPosts, syncFeedPost } from "./community/feedPost.js";
export { syncCheers } from "./community/cheers.js";
export { syncReport } from "./community/reports.js";
