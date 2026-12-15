import { cityKey, computeHighlights, placeKey, timeOfDay, type HighlightPost } from "./profileHighlights.js";

let seq = 0;
function post(over: Partial<HighlightPost> & { day?: number } = {}): HighlightPost {
  seq += 1;
  const { day, ...rest } = over;
  return {
    id: `p${seq}`,
    status: "visible",
    drinkTypeID: "latte",
    drinkName: null,
    drinkEmoji: null,
    rating: null,
    localHour: null,
    drankAt: new Date(Date.UTC(2026, 11, day ?? seq)),
    place: { name: "Fabrika", cityName: "Tbilisi", countryCode: "GE", mapItemID: "m1" },
    ...rest,
  };
}

describe("computeHighlights", () => {
  test("empty profile has nothing to say", () => {
    const h = computeHighlights([]);
    expect(h.topDrink).toBeNull();
    expect(h.topCity).toBeNull();
    expect(h.ratingAverage).toBeNull();
    expect(h.ratedCount).toBe(0);
    expect(h.timeOfDay).toBeNull();
    expect(h.bestCup).toBeNull();
    expect(h.countryCodes).toEqual([]);
  });

  test("top drink and city by count, a tie goes to the latest", () => {
    const paris = { name: "Molière", cityName: "Paris", countryCode: "FR", mapItemID: null };
    const h = computeHighlights([
      post({ drinkTypeID: "latte", day: 1 }),
      post({ drinkTypeID: "flatWhite", day: 2, place: paris }),
      post({ drinkTypeID: "latte", day: 3 }),
      post({ drinkTypeID: "flatWhite", day: 4, place: paris }),
    ]);
    expect(h.topDrink).toEqual({ drinkTypeID: "flatWhite", name: null, emoji: null });
    expect(h.topCity).toEqual({ cityName: "Paris", countryCode: "FR" });
  });

  test("hidden posts do not count", () => {
    const h = computeHighlights([
      post({ drinkTypeID: "latte" }),
      post({ drinkTypeID: "raf", status: "hidden" }),
      post({ drinkTypeID: "raf", status: "hidden" }),
    ]);
    expect(h.topDrink?.drinkTypeID).toBe("latte");
    expect(h.drinkTypeIDs).toEqual(["latte"]);
  });

  test("average rating, best cup is the latest top-rated", () => {
    const h = computeHighlights([
      post({ rating: 5, day: 1, drinkTypeID: "latte" }),
      post({ rating: 3, day: 2 }),
      post({ rating: 5, day: 3, drinkTypeID: "cortado" }),
      post({ rating: 4, day: 4 }),
      post({ rating: 9, day: 5 }),
      post({ day: 6 }),
    ]);
    expect(h.ratedCount).toBe(4);
    expect(h.ratingAverage).toBe(4.3);
    expect(h.bestCup?.drink.drinkTypeID).toBe("cortado");
    expect(h.bestCup?.rating).toBe(5);
    expect(h.bestCup?.placeName).toBe("Fabrika");
  });

  test("time of day from the local hour; posts without it are skipped", () => {
    expect(timeOfDay(8)).toBe("morning");
    expect(timeOfDay(11)).toBe("afternoon");
    expect(timeOfDay(17)).toBe("evening");
    const h = computeHighlights([
      post({ localHour: 8 }),
      post({ localHour: 19 }),
      post({ localHour: 20 }),
      post({ localHour: null }),
      post({ localHour: null }),
    ]);
    expect(h.timeOfDay).toBe("evening");
  });

  test("keys for In common: catalog drinks only, normalised city and place", () => {
    const h = computeHighlights([
      post({ place: { name: "Fabrika", cityName: " Tbilisi ", countryCode: "GE", mapItemID: null } }),
      post({ drinkTypeID: "0f0e-uuid", drinkName: "Matcha", drinkEmoji: "🍵" }),
    ]);
    expect(h.cityKeys).toEqual(["GE|tbilisi"]);
    expect(h.placeKeys).toEqual(["fabrika|tbilisi", "m1"]);
    expect(h.drinkTypeIDs).toEqual(["latte"]);
    expect(cityKey("Paris", null)).toBe("|paris");
    expect(placeKey({ name: null, cityName: "Paris", countryCode: "FR", mapItemID: null })).toBeNull();
  });
});
