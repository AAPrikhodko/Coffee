/**
 * C143 — what a public profile says about a member, from their visible
 * posts only (never from records they did not share).
 *
 * Written by the server next to the counts in `publicProfiles/{uid}.stats`
 * as `highlights`; the app turns it into "Usually drinks", "Mostly in",
 * the average rating, "Drinks it in the…", "Best cup" and, with the
 * viewer's own records, "In common with you".
 */

/** The parts of a post the highlights read. */
export interface HighlightPost {
  readonly id: string;
  readonly status: string;
  readonly drinkTypeID?: string | null;
  readonly drinkName?: string | null;
  readonly drinkEmoji?: string | null;
  readonly rating?: number | null;
  /** 0–23 on the author's phone when the record was saved (C143). */
  readonly localHour?: number | null;
  readonly drankAt?: Date | null;
  readonly place: {
    readonly name: string | null;
    readonly cityName: string | null;
    readonly countryCode: string | null;
    readonly mapItemID: string | null;
  };
}

export interface HighlightDrink {
  readonly drinkTypeID: string;
  /** Set for a member's own drink; `null` for a catalog drink. */
  readonly name: string | null;
  readonly emoji: string | null;
}

export type TimeOfDay = "morning" | "afternoon" | "evening";

export interface ProfileHighlights {
  readonly topDrink: HighlightDrink | null;
  readonly topCity: { readonly cityName: string; readonly countryCode: string | null } | null;
  /** One decimal; `null` with no rated post. */
  readonly ratingAverage: number | null;
  readonly ratedCount: number;
  readonly timeOfDay: TimeOfDay | null;
  readonly bestCup: {
    readonly postID: string;
    readonly drink: HighlightDrink;
    readonly rating: number;
    readonly placeName: string | null;
    readonly cityName: string | null;
    readonly countryCode: string | null;
  } | null;
  /** For "In common with you", compared on the viewer's phone. */
  readonly countryCodes: readonly string[];
  readonly cityKeys: readonly string[];
  readonly placeKeys: readonly string[];
  /** Catalog drinks only: a member's own drink ids mean nothing to others. */
  readonly drinkTypeIDs: readonly string[];
}

export const KEY_LIMIT = 200;

/** Same keys the app builds from its own records. */
export function cityKey(cityName: string, countryCode: string | null): string {
  return `${countryCode ?? ""}|${cityName.trim().toLowerCase()}`;
}

export function placeKey(place: HighlightPost["place"]): string | null {
  if (place.mapItemID) return place.mapItemID;
  if (place.name) return `${place.name.trim().toLowerCase()}|${(place.cityName ?? "").trim().toLowerCase()}`;
  return null;
}

export function timeOfDay(hour: number): TimeOfDay {
  if (hour < 11) return "morning";
  if (hour < 17) return "afternoon";
  return "evening";
}

function time(post: HighlightPost): number {
  return post.drankAt?.getTime() ?? 0;
}

/** Most frequent key; a tie goes to the one seen most recently. */
function mostFrequent<T>(posts: readonly HighlightPost[], key: (p: HighlightPost) => string | null,
  value: (p: HighlightPost) => T): T | null {
  const counts = new Map<string, { count: number; latest: number; value: T }>();
  for (const post of posts) {
    const k = key(post);
    if (k === null) continue;
    const entry = counts.get(k);
    if (entry) {
      entry.count += 1;
      if (time(post) > entry.latest) entry.latest = time(post);
    } else {
      counts.set(k, { count: 1, latest: time(post), value: value(post) });
    }
  }
  let best: { count: number; latest: number; value: T } | null = null;
  for (const entry of counts.values()) {
    if (!best || entry.count > best.count || (entry.count === best.count && entry.latest > best.latest)) {
      best = entry;
    }
  }
  return best?.value ?? null;
}

function drinkOf(post: HighlightPost): HighlightDrink {
  return {
    drinkTypeID: post.drinkTypeID ?? "",
    name: post.drinkName ?? null,
    emoji: post.drinkEmoji ?? null,
  };
}

function validRating(value: number | null | undefined): number | null {
  return typeof value === "number" && Number.isInteger(value) && value >= 1 && value <= 5 ? value : null;
}

function capped(values: Iterable<string>): string[] {
  return [...values].sort().slice(0, KEY_LIMIT);
}

export function computeHighlights(posts: readonly HighlightPost[]): ProfileHighlights {
  const visible = posts.filter((post) => post.status === "visible");

  const topDrink = mostFrequent(
    visible,
    (p) => (p.drinkTypeID ? p.drinkTypeID : null),
    drinkOf,
  );
  const topCity = mostFrequent(
    visible,
    (p) => (p.place.cityName ? cityKey(p.place.cityName, p.place.countryCode) : null),
    (p) => ({ cityName: p.place.cityName ?? "", countryCode: p.place.countryCode }),
  );

  const rated = visible.filter((p) => validRating(p.rating) !== null);
  const ratingSum = rated.reduce((sum, p) => sum + (validRating(p.rating) ?? 0), 0);
  const ratingAverage = rated.length > 0 ? Math.round((ratingSum / rated.length) * 10) / 10 : null;

  const timed = visible.filter((p) =>
    typeof p.localHour === "number" && Number.isInteger(p.localHour) && p.localHour >= 0 && p.localHour <= 23);
  const usualTime = mostFrequent(timed, (p) => timeOfDay(p.localHour ?? 0), (p) => timeOfDay(p.localHour ?? 0));

  // The latest cup with the highest rating.
  let best: HighlightPost | null = null;
  for (const post of rated) {
    const rating = validRating(post.rating) ?? 0;
    const bestRating = best ? validRating(best.rating) ?? 0 : 0;
    if (!best || rating > bestRating || (rating === bestRating && post.drankAt && best.drankAt
      && post.drankAt.getTime() > best.drankAt.getTime())) {
      best = post;
    }
  }

  const countries = new Set<string>();
  const cities = new Set<string>();
  const places = new Set<string>();
  const drinks = new Set<string>();
  for (const post of visible) {
    if (post.place.countryCode) countries.add(post.place.countryCode);
    if (post.place.cityName) cities.add(cityKey(post.place.cityName, post.place.countryCode));
    const key = placeKey(post.place);
    if (key) places.add(key);
    if (post.drinkTypeID && !post.drinkName) drinks.add(post.drinkTypeID);
  }

  return {
    topDrink,
    topCity,
    ratingAverage,
    ratedCount: rated.length,
    timeOfDay: usualTime,
    bestCup: best ? {
      postID: best.id,
      drink: drinkOf(best),
      rating: validRating(best.rating) ?? 0,
      placeName: best.place.name,
      cityName: best.place.cityName,
      countryCode: best.place.countryCode,
    } : null,
    countryCodes: capped(countries),
    cityKeys: capped(cities),
    placeKeys: capped(places),
    drinkTypeIDs: capped(drinks),
  };
}
