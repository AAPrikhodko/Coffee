/**
 * C140 — the community feed is written only here.
 *
 * `syncFeedPost` follows every record write. A member's record is
 * copied to `/feed/{uid}_{recordID}` when it was created after they
 * joined and after their last "Remove my posts from the feed"; any
 * other record has no post, and an existing one is taken down. Photos
 * are copied to `feed/` (so a post never exposes the private record
 * photo's download token) and each copy passes a SafeSearch check
 * first. Notes and coordinates never leave the record; the place's
 * address does (decided 2026-12-15: the member accepts it when they
 * turn sharing on), so others can find the café in Maps.
 *
 * `syncAuthorPosts` follows the public profile: leaving deletes every
 * post, "Remove my posts" deletes those published before the stamp,
 * and a new name, avatar or country is copied onto every post.
 *
 * Moderation outlives the post (2026-12-22): taking a hidden post down
 * leaves `/hiddenPosts/{postID}`, and publishing that record again
 * brings it back hidden. Otherwise "Only me" and back would show it.
 *
 * The logic is pure (`run…` with injected deps) so it is unit-tested
 * without emulators; the triggers at the bottom only wire Firestore,
 * Storage and Vision in.
 */

import { randomUUID } from "node:crypto";
import { logger } from "firebase-functions";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { getApp } from "firebase-admin/app";
import { computeHighlights, type HighlightPost, type ProfileHighlights } from "./profileHighlights.js";

// MARK: - Shapes

/** The parts of `/users/{uid}/records/{recordID}` a post uses. */
export interface FeedRecord {
  readonly drinkTypeID: string;
  readonly drinkSizeID: string | null;
  readonly priceAmount: string | null;
  readonly priceCurrency: string | null;
  readonly rating: number | null;
  readonly drankAt: Date;
  /** 0–23 on the author's phone when saved (C143); `null` on older records. */
  readonly localHour: number | null;
  readonly createdAt: Date;
  readonly place: FeedPlace;
  /** Storage paths of the record's own photos, in order. */
  readonly photoPaths: readonly string[];
  /** `share.enabled == false` keeps a record out (not set by 1.1). */
  readonly shareDisabled: boolean;
}

export interface FeedPlace {
  readonly name: string | null;
  readonly cityName: string | null;
  readonly countryCode: string | null;
  readonly mapItemID: string | null;
  readonly placeTypeID: string | null;
  /** The café's, or the street address of the pin (2026-12-15). */
  readonly address?: string | null;
}

/** The parts of `/publicProfiles/{uid}` that decide and label posts. */
export interface AuthorProfile {
  readonly displayName: string;
  readonly avatarURL: string | null;
  readonly countryCode: string | null;
  readonly joinedAt: Date;
  readonly postsClearedAt: Date | null;
  readonly postingSuspended: boolean;
}

/** What the server keeps about a post it already wrote. */
export interface ExistingPost {
  readonly id: string;
  readonly authorID: string;
  /** Kept by `syncCheers` (C142). */
  readonly cheersCount: number;
  /** Members' reports, kept by `syncReport` (C144). */
  readonly reportCount?: number;
  readonly recordCreatedAt: Date;
  readonly status: string;
  /** Why it is hidden: `reports`, or `manual` from the console. */
  readonly hiddenReason?: string | null;
  /** Record photo paths the copies were made from. */
  readonly photoSources: readonly string[];
  /** The copies in `feed/`. */
  readonly photoPaths: readonly string[];
  readonly place: FeedPlace;
  /** C143: read for the profile highlights. */
  readonly drinkTypeID?: string | null;
  readonly drinkName?: string | null;
  readonly drinkEmoji?: string | null;
  readonly rating?: number | null;
  readonly localHour?: number | null;
  readonly drankAt?: Date | null;
}

/** `/hiddenPosts/{postID}`: a hidden post that is currently taken down. */
export interface HiddenMark {
  readonly authorID: string;
  readonly hiddenReason: string | null;
  readonly reportCount: number;
}

export interface CustomDrink {
  readonly name: string;
  readonly emoji: string;
}

/** Fields written to a post; `createdAt` is added on first write. */
export interface PostFields {
  readonly authorID: string;
  readonly authorDisplayName: string;
  readonly authorAvatarURL: string | null;
  readonly authorCountryCode: string | null;
  readonly drinkTypeID: string;
  readonly drinkName: string | null;
  readonly drinkEmoji: string | null;
  readonly drinkSizeID: string | null;
  readonly priceAmount: string | null;
  readonly priceCurrency: string | null;
  readonly rating: number | null;
  readonly place: FeedPlace;
  readonly photoURLs: readonly string[];
  readonly photoPaths: readonly string[];
  readonly photoSources: readonly string[];
  readonly drankAt: Date;
  readonly localHour: number | null;
  readonly recordCreatedAt: Date;
}

export interface ProfileStats {
  readonly cups: number;
  readonly countries: number;
  readonly cities: number;
  readonly places: number;
  /** Cheers on visible posts (C142). */
  readonly cheers: number;
  /** C143: what the public profile says, from visible posts. */
  readonly highlights: ProfileHighlights;
}

export interface FeedDeps {
  readonly loadProfile: (uid: string) => Promise<AuthorProfile | null>;
  readonly loadPost: (postID: string) => Promise<ExistingPost | null>;
  readonly loadCustomDrink: (uid: string, drinkTypeID: string) => Promise<CustomDrink | null>;
  /**
   * Creates (with `createdAt`, `cheersCount: 0`, `status: visible`) or
   * updates. A new post with a `hidden` mark starts hidden, and the mark
   * goes away: the post carries it again.
   */
  readonly writePost: (postID: string, fields: PostFields, isNew: boolean, hidden: HiddenMark | null) => Promise<void>;
  readonly deletePost: (postID: string) => Promise<void>;
  readonly loadHiddenMark: (postID: string) => Promise<HiddenMark | null>;
  /** Does nothing for a deleted account: nobody is left to publish. */
  readonly saveHiddenMark: (postID: string, mark: HiddenMark) => Promise<void>;
  /** Copies a Storage object and returns a download URL for the copy. */
  readonly copyPhoto: (source: string, destination: string) => Promise<string>;
  /** `true` when SafeSearch finds nothing likely adult, violent or racy. */
  readonly isPhotoSafe: (path: string) => Promise<boolean>;
  readonly deleteFile: (path: string) => Promise<void>;
  readonly listAuthorPosts: (uid: string) => Promise<readonly ExistingPost[]>;
  /** C143 (2026-12-15): every record of a member, for the profile stats. */
  readonly listAuthorRecords: (uid: string) => Promise<readonly HighlightPost[]>;
  readonly writeStats: (uid: string, stats: ProfileStats, postCount: number) => Promise<void>;
  readonly updateAuthorOnPosts: (
    postIDs: readonly string[],
    author: { displayName: string; avatarURL: string | null; countryCode: string | null },
  ) => Promise<void>;
  /** Short random suffix, so a replaced photo never hits a cached URL. */
  readonly makeSuffix: () => string;
}

// MARK: - Paths

export function postID(uid: string, recordID: string): string {
  return `${uid}_${recordID}`;
}

function recordPhotoPrefix(uid: string, recordID: string): string {
  return `users/${uid}/records/${recordID}/`;
}

/**
 * Storage path of a Firebase download URL, or `null`. Only a photo of
 * this very record is accepted: a record could otherwise name someone
 * else's private photo and have the server publish it.
 */
export function recordPhotoPath(url: string, uid: string, recordID: string): string | null {
  const match = /\/o\/([^?#]+)/.exec(url);
  if (!match?.[1]) return null;
  let path: string;
  try {
    path = decodeURIComponent(match[1]);
  } catch {
    return null;
  }
  if (!path.startsWith(recordPhotoPrefix(uid, recordID))) return null;
  if (path.includes("..")) return null;
  return path;
}

// MARK: - Parsing

function str(value: unknown): string | null {
  return typeof value === "string" && value.length > 0 ? value : null;
}

function hour(value: unknown): number | null {
  return typeof value === "number" && Number.isInteger(value) && value >= 0 && value <= 23 ? value : null;
}

function date(value: unknown): Date | null {
  if (value instanceof Date) return value;
  if (value instanceof Timestamp) return value.toDate();
  if (value && typeof (value as { toDate?: unknown }).toDate === "function") {
    return (value as { toDate: () => Date }).toDate();
  }
  return null;
}

function parsePlace(value: unknown): FeedPlace {
  const place = (value ?? {}) as Record<string, unknown>;
  return {
    name: str(place["name"]),
    cityName: str(place["cityName"]),
    countryCode: str(place["countryCode"]),
    mapItemID: str(place["mapItemID"]),
    placeTypeID: str(place["placeTypeID"]),
    address: streetAddress(place["address"]),
  };
}

/** The app falls back to "41.7151, 44.8271" when geocoding finds no
 *  address: coordinates never leave the record. */
export function streetAddress(value: unknown): string | null {
  const text = str(value);
  if (!text || /^\s*-?\d+(\.\d+)?\s*,\s*-?\d+(\.\d+)?\s*$/.test(text)) return null;
  return text;
}

/** `null` when the document is not a usable record. */
export function parseRecord(
  data: Record<string, unknown>,
  uid: string,
  recordID: string,
): FeedRecord | null {
  const drinkTypeID = str(data["drinkTypeID"]);
  const createdAt = date(data["createdAt"]);
  if (!drinkTypeID || !createdAt) return null;
  const rating = typeof data["rating"] === "number" && Number.isInteger(data["rating"])
    ? data["rating"]
    : null;
  const urls = Array.isArray(data["photoURLs"]) ? data["photoURLs"] : [];
  const share = (data["share"] ?? {}) as Record<string, unknown>;
  return {
    drinkTypeID,
    drinkSizeID: str(data["drinkSizeID"]),
    priceAmount: str(data["priceAmount"]),
    priceCurrency: str(data["priceCurrency"]),
    rating,
    drankAt: date(data["date"]) ?? createdAt,
    localHour: hour(data["localHour"]),
    createdAt,
    place: parsePlace(data["place"]),
    photoPaths: urls
      .map((url) => (typeof url === "string" ? recordPhotoPath(url, uid, recordID) : null))
      .filter((path): path is string => path !== null),
    shareDisabled: share["enabled"] === false,
  };
}

/** Only what the profile stats read: no price, address or notes. */
export function recordForStats(id: string, record: FeedRecord): HighlightPost {
  return {
    id,
    status: "visible",
    drinkTypeID: record.drinkTypeID,
    drinkName: null,
    drinkEmoji: null,
    rating: record.rating,
    localHour: record.localHour,
    drankAt: record.drankAt,
    place: record.place,
  };
}

export function parseProfile(data: Record<string, unknown>): AuthorProfile | null {
  const displayName = str(data["displayName"]);
  const joinedAt = date(data["joinedAt"]);
  if (!displayName || !joinedAt) return null;
  return {
    displayName,
    avatarURL: str(data["avatarURL"]),
    countryCode: str(data["countryCode"]),
    joinedAt,
    postsClearedAt: date(data["postsClearedAt"]),
    postingSuspended: data["postingSuspended"] === true,
  };
}

export function parsePost(id: string, data: Record<string, unknown>): ExistingPost {
  const strings = (value: unknown): string[] =>
    Array.isArray(value) ? value.filter((v): v is string => typeof v === "string") : [];
  const cheers = data["cheersCount"];
  return {
    id,
    authorID: str(data["authorID"]) ?? "",
    cheersCount: typeof cheers === "number" && Number.isFinite(cheers) ? Math.max(0, Math.floor(cheers)) : 0,
    reportCount: typeof data["reportCount"] === "number" ? data["reportCount"] : 0,
    recordCreatedAt: date(data["recordCreatedAt"]) ?? date(data["createdAt"]) ?? new Date(0),
    status: str(data["status"]) ?? "visible",
    hiddenReason: str(data["hiddenReason"]),
    photoSources: strings(data["photoSources"]),
    photoPaths: strings(data["photoPaths"]),
    place: parsePlace(data["place"]),
    drinkTypeID: str(data["drinkTypeID"]),
    drinkName: str(data["drinkName"]),
    drinkEmoji: str(data["drinkEmoji"]),
    rating: typeof data["rating"] === "number" ? data["rating"] : null,
    localHour: hour(data["localHour"]),
    drankAt: date(data["drankAt"]),
  };
}

// MARK: - Decisions

/**
 * 2026-12-20: coffee logged more than a day after it was drunk stays
 * out of the feed: "Now drinking" would show it on top as fresh. Measured
 * against when the record was saved, so posts never age out later.
 */
export const BACKDATED_LIMIT_MS = 24 * 60 * 60 * 1000;

export function isBackdated(record: FeedRecord): boolean {
  return record.createdAt.getTime() - record.drankAt.getTime() > BACKDATED_LIMIT_MS;
}

/** Whether a record belongs in the feed for this author right now. */
export function isPublishable(record: FeedRecord | null, profile: AuthorProfile | null): boolean {
  if (!record || !profile) return false;
  if (profile.postingSuspended || record.shareDisabled) return false;
  if (isBackdated(record)) return false;
  if (record.createdAt.getTime() < profile.joinedAt.getTime()) return false;
  if (profile.postsClearedAt && record.createdAt.getTime() <= profile.postsClearedAt.getTime()) {
    return false;
  }
  return true;
}

export function computeStats(posts: readonly ExistingPost[]): ProfileStats {
  const visible = posts.filter((post) => post.status === "visible");
  const countries = new Set<string>();
  const cities = new Set<string>();
  const places = new Set<string>();
  for (const { place } of visible) {
    if (place.countryCode) countries.add(place.countryCode);
    if (place.cityName) cities.add(`${place.countryCode ?? ""}|${place.cityName}`);
    const placeKey = place.mapItemID ?? (place.name ? `${place.name}|${place.cityName ?? ""}` : null);
    if (placeKey) places.add(placeKey);
  }
  const cheers = visible.reduce((sum, post) => sum + post.cheersCount, 0);
  return {
    cups: visible.length,
    countries: countries.size,
    cities: cities.size,
    places: places.size,
    cheers,
    highlights: computeHighlights(visible),
  };
}

const CUSTOM_DRINK_ID = /^[0-9A-Fa-f-]{36}$/;

/**
 * C143 (decided 2026-12-15): a member's profile shows all their coffee,
 * not only what is in the feed — joining the feed agrees to it. Counts
 * and highlights come from every record (only the fields below: never
 * price, address or notes); cheers from the visible posts.
 */
export function memberStats(records: readonly HighlightPost[], posts: readonly ExistingPost[]): ProfileStats {
  const countries = new Set<string>();
  const cities = new Set<string>();
  const places = new Set<string>();
  for (const { place } of records) {
    if (place.countryCode) countries.add(place.countryCode);
    if (place.cityName) cities.add(`${place.countryCode ?? ""}|${place.cityName}`);
    const placeKey = place.mapItemID ?? (place.name ? `${place.name}|${place.cityName ?? ""}` : null);
    if (placeKey) places.add(placeKey);
  }
  const cheers = posts
    .filter((post) => post.status === "visible")
    .reduce((sum, post) => sum + post.cheersCount, 0);
  return {
    cups: records.length,
    countries: countries.size,
    cities: cities.size,
    places: places.size,
    cheers,
    highlights: computeHighlights(records),
  };
}

/** Puts the member's own drink names on the drinks the profile names. */
async function withCustomDrinkNames(uid: string, stats: ProfileStats, deps: FeedDeps): Promise<ProfileStats> {
  const named = async <T extends { drinkTypeID: string; name: string | null; emoji: string | null }>(
    drink: T,
  ): Promise<T> => {
    if (drink.name || !CUSTOM_DRINK_ID.test(drink.drinkTypeID)) return drink;
    const custom = await deps.loadCustomDrink(uid, drink.drinkTypeID);
    return custom ? { ...drink, name: custom.name, emoji: custom.emoji || null } : drink;
  };
  const h = stats.highlights;
  return {
    ...stats,
    highlights: {
      ...h,
      topDrink: h.topDrink ? await named(h.topDrink) : null,
      bestCup: h.bestCup ? { ...h.bestCup, drink: await named(h.bestCup.drink) } : null,
      drinkTypeIDs: h.drinkTypeIDs.filter((id) => !CUSTOM_DRINK_ID.test(id)),
    },
  };
}

/** Recounts a member's profile; `posts` overrides the stored list. */
export async function refreshMemberStats(
  uid: string,
  deps: Pick<FeedDeps, "listAuthorPosts" | "listAuthorRecords" | "loadCustomDrink" | "writeStats">,
  posts?: readonly ExistingPost[],
): Promise<void> {
  const [records, list] = await Promise.all([
    deps.listAuthorRecords(uid),
    posts ? Promise.resolve(posts) : deps.listAuthorPosts(uid),
  ]);
  const stats = await withCustomDrinkNames(uid, memberStats(records, list), deps as FeedDeps);
  await deps.writeStats(uid, stats, list.length);
}

function sameList(a: readonly string[], b: readonly string[]): boolean {
  return a.length === b.length && a.every((value, index) => value === b[index]);
}

// MARK: - Record → post

export type FeedPostOutcome = "published" | "updated" | "removed" | "skipped";

async function deletePostAndPhotos(post: ExistingPost, deps: FeedDeps): Promise<void> {
  // Before the delete: if it fails, the post stays up, still hidden.
  if (post.status === "hidden") {
    await deps.saveHiddenMark(post.id, {
      authorID: post.authorID,
      hiddenReason: post.hiddenReason ?? null,
      reportCount: post.reportCount ?? 0,
    });
  }
  await deps.deletePost(post.id);
  for (const path of post.photoPaths) {
    try {
      await deps.deleteFile(path);
    } catch (error) {
      logger.warn("feed: photo delete failed", { path, error: String(error) });
    }
  }
}

async function refreshStats(uid: string, deps: FeedDeps): Promise<void> {
  await refreshMemberStats(uid, deps);
}

/** Copies photos that pass SafeSearch; a failed check drops the photo. */
async function publishPhotos(
  id: string,
  sources: readonly string[],
  deps: FeedDeps,
): Promise<{ urls: string[]; paths: string[] }> {
  const urls: string[] = [];
  const paths: string[] = [];
  const suffix = deps.makeSuffix();
  for (const [index, source] of sources.entries()) {
    const destination = `feed/${id}_${index}_${suffix}.jpg`;
    try {
      const url = await deps.copyPhoto(source, destination);
      if (await deps.isPhotoSafe(destination)) {
        urls.push(url);
        paths.push(destination);
      } else {
        logger.info("feed: photo held back by SafeSearch", { postID: id, index });
        await deps.deleteFile(destination);
      }
    } catch (error) {
      logger.error("feed: photo not published", { postID: id, index, error: String(error) });
      await deps.deleteFile(destination).catch(() => undefined);
    }
  }
  return { urls, paths };
}

export async function runSyncFeedPost(
  uid: string,
  recordID: string,
  recordData: Record<string, unknown> | null,
  deps: FeedDeps,
): Promise<FeedPostOutcome> {
  const id = postID(uid, recordID);
  const record = recordData ? parseRecord(recordData, uid, recordID) : null;
  const [profile, existing] = await Promise.all([
    deps.loadProfile(uid),
    deps.loadPost(id),
  ]);

  if (!record || !profile || !isPublishable(record, profile)) {
    if (existing) await deletePostAndPhotos(existing, deps);
    // Every record counts in a member's profile, posted or not.
    if (profile || existing) await refreshStats(uid, deps);
    return existing ? "removed" : "skipped";
  }

  const customDrink = await deps.loadCustomDrink(uid, record.drinkTypeID);

  let photoURLs: readonly string[];
  let photoPaths: readonly string[];
  let previous: readonly string[] = [];
  if (existing && sameList(existing.photoSources, record.photoPaths)) {
    // Unchanged photos keep their copies; URLs are rebuilt by the
    // adapter from the stored paths.
    photoPaths = existing.photoPaths;
    photoURLs = [];
  } else {
    const published = await publishPhotos(id, record.photoPaths, deps);
    photoURLs = published.urls;
    photoPaths = published.paths;
    previous = (existing?.photoPaths ?? []).filter((path) => !published.paths.includes(path));
  }

  const fields: PostFields = {
    authorID: uid,
    authorDisplayName: profile.displayName,
    authorAvatarURL: profile.avatarURL,
    authorCountryCode: profile.countryCode,
    drinkTypeID: record.drinkTypeID,
    drinkName: customDrink?.name ?? null,
    drinkEmoji: customDrink?.emoji ?? null,
    drinkSizeID: record.drinkSizeID,
    priceAmount: record.priceAmount,
    priceCurrency: record.priceCurrency,
    rating: record.rating,
    place: record.place,
    photoURLs,
    photoPaths,
    photoSources: record.photoPaths,
    drankAt: record.drankAt,
    localHour: record.localHour,
    recordCreatedAt: record.createdAt,
  };
  const hidden = existing ? null : await deps.loadHiddenMark(id);
  await deps.writePost(id, fields, existing === null, hidden);

  for (const path of previous) {
    await deps.deleteFile(path).catch((error: unknown) =>
      logger.warn("feed: old photo delete failed", { path, error: String(error) }));
  }
  await refreshStats(uid, deps);
  return existing ? "updated" : "published";
}

// MARK: - Profile → posts

export interface AuthorSyncResult {
  readonly removed: number;
  readonly relabelled: number;
}

export async function runSyncAuthorPosts(
  uid: string,
  before: AuthorProfile | null,
  after: AuthorProfile | null,
  deps: FeedDeps,
): Promise<AuthorSyncResult> {
  if (!before && !after) return { removed: 0, relabelled: 0 };
  const posts = await deps.listAuthorPosts(uid);

  if (!after) {
    for (const post of posts) await deletePostAndPhotos(post, deps);
    return { removed: posts.length, relabelled: 0 };
  }

  let removed = 0;
  let kept = posts;
  const cleared = after.postsClearedAt;
  if (cleared && cleared.getTime() !== before?.postsClearedAt?.getTime()) {
    const gone = posts.filter((post) => post.recordCreatedAt.getTime() <= cleared.getTime());
    for (const post of gone) await deletePostAndPhotos(post, deps);
    removed = gone.length;
    kept = posts.filter((post) => !gone.includes(post));
    await refreshMemberStats(uid, deps, kept);
  } else if (!before) {
    // Just joined: the profile shows their coffee from the start.
    await refreshMemberStats(uid, deps, kept);
  }

  const relabel = before !== null && (
    before.displayName !== after.displayName
    || before.avatarURL !== after.avatarURL
    || before.countryCode !== after.countryCode
  );
  if (relabel && kept.length > 0) {
    await deps.updateAuthorOnPosts(kept.map((post) => post.id), {
      displayName: after.displayName,
      avatarURL: after.avatarURL,
      countryCode: after.countryCode,
    });
  }
  return { removed, relabelled: relabel ? kept.length : 0 };
}

// MARK: - Firebase wiring

const REGION = "europe-west1";
/** SafeSearch levels that keep a photo out of the feed. */
const BLOCKING = new Set(["LIKELY", "VERY_LIKELY"]);

function downloadURL(bucket: string, path: string, token: string): string {
  return `https://firebasestorage.googleapis.com/v0/b/${bucket}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
}

/** Firestore, Storage and Vision; shared with `syncCheers`. */
export function liveDeps(): FeedDeps {
  const db = getFirestore();
  const bucket = getStorage().bucket();

  async function photoURL(path: string): Promise<string | null> {
    const [metadata] = await bucket.file(path).getMetadata();
    const token = String(metadata.metadata?.["firebaseStorageDownloadTokens"] ?? "").split(",")[0];
    return token ? downloadURL(bucket.name, path, token) : null;
  }

  return {
    loadProfile: async (uid) => {
      const snap = await db.doc(`publicProfiles/${uid}`).get();
      return snap.exists ? parseProfile(snap.data() ?? {}) : null;
    },
    loadPost: async (id) => {
      const snap = await db.doc(`feed/${id}`).get();
      return snap.exists ? parsePost(id, snap.data() ?? {}) : null;
    },
    loadCustomDrink: async (uid, drinkTypeID) => {
      if (!/^[0-9A-Fa-f-]{36}$/.test(drinkTypeID)) return null;
      const snap = await db.doc(`users/${uid}/drinkTypes/${drinkTypeID}`).get();
      const name = str(snap.get("name"));
      return name ? { name, emoji: str(snap.get("emoji")) ?? "" } : null;
    },
    writePost: async (id, fields, isNew, hidden) => {
      // Unchanged photos come back without URLs: rebuild them from the
      // stored copies so a token rotation never breaks old posts.
      let urls = [...fields.photoURLs];
      if (urls.length === 0 && fields.photoPaths.length > 0) {
        urls = (await Promise.all(fields.photoPaths.map(photoURL)))
          .filter((url): url is string => url !== null);
      }
      const data = {
        ...fields,
        photoURLs: urls,
        drankAt: Timestamp.fromDate(fields.drankAt),
        recordCreatedAt: Timestamp.fromDate(fields.recordCreatedAt),
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (isNew) {
        const batch = db.batch();
        batch.set(db.doc(`feed/${id}`), {
          ...data,
          createdAt: FieldValue.serverTimestamp(),
          cheersCount: 0,
          ...(hidden
            ? { status: "hidden", hiddenReason: hidden.hiddenReason, reportCount: hidden.reportCount }
            : { status: "visible" }),
        });
        if (hidden) batch.delete(db.doc(`hiddenPosts/${id}`));
        await batch.commit();
      } else {
        await db.doc(`feed/${id}`).update(data);
      }
    },
    deletePost: async (id) => {
      await db.recursiveDelete(db.doc(`feed/${id}`));
    },
    loadHiddenMark: async (id) => {
      const snap = await db.doc(`hiddenPosts/${id}`).get();
      if (!snap.exists) return null;
      const reports: unknown = snap.get("reportCount");
      return {
        authorID: str(snap.get("authorID")) ?? "",
        hiddenReason: str(snap.get("hiddenReason")),
        reportCount: typeof reports === "number" ? reports : 0,
      };
    },
    saveHiddenMark: async (id, mark) => {
      try {
        await getAuth().getUser(mark.authorID);
      } catch (error) {
        if ((error as { code?: string }).code === "auth/user-not-found") return;
        throw error;
      }
      await db.doc(`hiddenPosts/${id}`).set({ ...mark, savedAt: FieldValue.serverTimestamp() });
    },
    copyPhoto: async (source, destination) => {
      const token = randomUUID();
      await bucket.file(source).copy(bucket.file(destination), {
        contentType: "image/jpeg",
        metadata: { firebaseStorageDownloadTokens: token },
      });
      return downloadURL(bucket.name, destination, token);
    },
    isPhotoSafe: async (path) => {
      const credential = getApp().options.credential;
      const accessToken = credential ? (await credential.getAccessToken()).access_token : null;
      if (!accessToken) throw new Error("no credential for Vision");
      const response = await fetch("https://vision.googleapis.com/v1/images:annotate", {
        method: "POST",
        headers: { "Authorization": `Bearer ${accessToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          requests: [{
            image: { source: { imageUri: `gs://${bucket.name}/${path}` } },
            features: [{ type: "SAFE_SEARCH_DETECTION" }],
          }],
        }),
      });
      if (!response.ok) throw new Error(`Vision ${response.status}: ${await response.text()}`);
      const body = await response.json() as {
        responses?: { safeSearchAnnotation?: Record<string, string>; error?: { message?: string } }[];
      };
      const result = body.responses?.[0];
      if (!result?.safeSearchAnnotation) throw new Error(`Vision: ${result?.error?.message ?? "no answer"}`);
      const annotation = result.safeSearchAnnotation;
      return !["adult", "violence", "racy"].some((key) => BLOCKING.has(annotation[key] ?? ""));
    },
    deleteFile: async (path) => {
      await bucket.file(path).delete({ ignoreNotFound: true });
    },
    listAuthorPosts: async (uid) => {
      const snap = await db.collection("feed").where("authorID", "==", uid).get();
      return snap.docs.map((doc) => parsePost(doc.id, doc.data()));
    },
    listAuthorRecords: async (uid) => {
      const snap = await db.collection(`users/${uid}/records`).get();
      return snap.docs.flatMap((doc) => {
        const record = parseRecord(doc.data(), uid, doc.id);
        return record ? [recordForStats(doc.id, record)] : [];
      });
    },
    writeStats: async (uid, stats, postCount) => {
      const ref = db.doc(`publicProfiles/${uid}`);
      // The member may have left meanwhile; never recreate the profile.
      await ref.update({ stats, postCount }).catch((error: unknown) => {
        if ((error as { code?: number }).code !== 5) throw error;
      });
    },
    updateAuthorOnPosts: async (ids, author) => {
      for (let start = 0; start < ids.length; start += 400) {
        const batch = db.batch();
        for (const id of ids.slice(start, start + 400)) {
          batch.update(db.doc(`feed/${id}`), {
            authorDisplayName: author.displayName,
            authorAvatarURL: author.avatarURL,
            authorCountryCode: author.countryCode,
          });
        }
        await batch.commit();
      }
    },
    makeSuffix: () => randomUUID().slice(0, 8),
  };
}

export const syncFeedPost = onDocumentWritten(
  { document: "users/{uid}/records/{recordID}", region: REGION, retry: false },
  async (event) => {
    const uid = event.params["uid"];
    const recordID = event.params["recordID"];
    if (typeof uid !== "string" || typeof recordID !== "string") return;
    const after = event.data?.after;
    const data = after?.exists ? (after.data() ?? null) : null;
    const outcome = await runSyncFeedPost(uid, recordID, data, liveDeps());
    if (outcome !== "skipped") logger.info("syncFeedPost", { uid, recordID, outcome });
  },
);

export const syncAuthorPosts = onDocumentWritten(
  { document: "publicProfiles/{uid}", region: REGION, retry: false },
  async (event) => {
    const uid = event.params["uid"];
    if (typeof uid !== "string") return;
    const before = event.data?.before;
    const after = event.data?.after;
    const result = await runSyncAuthorPosts(
      uid,
      before?.exists ? parseProfile(before.data() ?? {}) : null,
      after?.exists ? parseProfile(after.data() ?? {}) : null,
      liveDeps(),
    );
    if (result.removed > 0 || result.relabelled > 0) logger.info("syncAuthorPosts", { uid, ...result });
  },
);
