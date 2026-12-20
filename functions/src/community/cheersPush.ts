/**
 * C146a — "Want to try" push.
 *
 * When someone saves a post, its author's devices get one push:
 * "☕ {name}" / "wants to try your cup from {café}" (2026-12-20). The
 * text is localized on the device (`loc-key`), so the server never
 * needs to know the author's language; the café is a name, never
 * declined. A tap opens the post (`data.postID`); pushes about one
 * post stack together (`thread-id`).
 *
 * Devices register themselves at `users/{uid}/devices/{fcmToken}`; a
 * token FCM reports as gone is deleted here. At most one push per
 * author per `PUSH_WINDOW_MS`: a burst of saves is one buzz, the rest
 * show as the count in the app. The last push time lives in
 * `pushState/{uid}`, which only the server reads or writes.
 */

import { logger } from "firebase-functions";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";

export const PUSH_WINDOW_MS = 15 * 60 * 1000;

export interface CheersPushMessage {
  readonly postID: string;
  readonly cheererName: string;
  readonly placeName: string | null;
}

export interface CheersPushDeps {
  readonly loadPost: (postID: string) => Promise<{ authorID: string; status: string; placeName: string | null } | null>;
  readonly loadDisplayName: (uid: string) => Promise<string | null>;
  readonly listTokens: (uid: string) => Promise<string[]>;
  readonly lastPushAt: (uid: string) => Promise<Date | null>;
  readonly setLastPushAt: (uid: string, at: Date) => Promise<void>;
  /** Sends to every token; returns the tokens FCM says are gone. */
  readonly send: (tokens: readonly string[], message: CheersPushMessage) => Promise<string[]>;
  readonly deleteToken: (uid: string, token: string) => Promise<void>;
  readonly now: () => Date;
}

export type CheersPushOutcome = "sent" | "throttled" | "noDevices" | "skipped";

export async function runCheersPush(
  postID: string,
  cheererID: string,
  deps: CheersPushDeps,
): Promise<CheersPushOutcome> {
  const post = await deps.loadPost(postID);
  if (!post || post.status !== "visible" || post.authorID === cheererID) return "skipped";

  const now = deps.now();
  const last = await deps.lastPushAt(post.authorID);
  if (last && now.getTime() - last.getTime() < PUSH_WINDOW_MS) return "throttled";

  const tokens = await deps.listTokens(post.authorID);
  if (tokens.length === 0) return "noDevices";

  const cheererName = await deps.loadDisplayName(cheererID);
  if (!cheererName) return "skipped";

  // Claimed before sending: a second save landing meanwhile is throttled.
  await deps.setLastPushAt(post.authorID, now);
  const gone = await deps.send(tokens, { postID, cheererName, placeName: post.placeName });
  for (const token of gone) await deps.deleteToken(post.authorID, token);
  return "sent";
}

const GONE_TOKEN_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

export function liveCheersPushDeps(): CheersPushDeps {
  const db = getFirestore();
  return {
    loadPost: async (postID) => {
      const snap = await db.doc(`feed/${postID}`).get();
      const data = snap.data();
      if (!data || typeof data["authorID"] !== "string") return null;
      const place = data["place"] as { name?: unknown } | undefined;
      return {
        authorID: data["authorID"],
        status: typeof data["status"] === "string" ? data["status"] : "visible",
        placeName: typeof place?.name === "string" && place.name.length > 0 ? place.name : null,
      };
    },
    loadDisplayName: async (uid) => {
      const name = (await db.doc(`publicProfiles/${uid}`).get()).get("displayName");
      return typeof name === "string" && name.length > 0 ? name : null;
    },
    listTokens: async (uid) => {
      const refs = await db.collection(`users/${uid}/devices`).listDocuments();
      return refs.map((ref) => ref.id);
    },
    lastPushAt: async (uid) => {
      const at = (await db.doc(`pushState/${uid}`).get()).get("cheersPushAt");
      return at instanceof Timestamp ? at.toDate() : null;
    },
    setLastPushAt: async (uid, at) => {
      await db.doc(`pushState/${uid}`).set(
        { cheersPushAt: Timestamp.fromDate(at), updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      );
    },
    send: async (tokens, message) => {
      const response = await getMessaging().sendEachForMulticast({
        tokens: [...tokens],
        data: { kind: "cheers", postID: message.postID },
        apns: {
          payload: {
            aps: {
              alert: {
                titleLocKey: "push.cheers.title",
                titleLocArgs: [message.cheererName],
                locKey: message.placeName ? "push.cheers.body" : "push.cheers.body.noPlace",
                locArgs: message.placeName ? [message.placeName] : [],
              },
              sound: "default",
              threadId: message.postID,
            },
          },
        },
      });
      const gone: string[] = [];
      response.responses.forEach((result, index) => {
        const code = result.error?.code;
        if (code && GONE_TOKEN_CODES.has(code)) gone.push(tokens[index] as string);
        else if (code) logger.warn("cheersPush: send failed", { code });
      });
      return gone;
    },
    deleteToken: async (uid, token) => {
      await db.doc(`users/${uid}/devices/${token}`).delete();
    },
    now: () => new Date(),
  };
}
