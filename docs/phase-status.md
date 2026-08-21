# Phase Status

> Живой документ. Обновляется в конце каждой сессии — только то, что **изменилось**.
> Стабильная карта фаз — в [phase-plan.md](phase-plan.md). Product spec — в [coffee.md](../coffee.md). Legacy MVVM-код по фазам — в [legacy-reference.md](legacy-reference.md).
>
> **Audit trail** (что когда сделано) — `git log` + commit messages + agent transcripts. Отдельная "История обновлений" больше не ведётся: за два года она разрослась до ~900 KB и перестала читаться инструментами.

**Last update:** 2026-08-21 — **backend-сессия**: закрыты три долга (`functions-node20-eol`, `account-delete-firestore-cleanup`, `fx-firestore-deadcode`).

- **Node 22.** Рантайм функций поднят с Node 20, который выводится из эксплуатации 2026-10-30 — после этой даты деплой был бы невозможен. Заодно всплыло, что jest / ts-jest / `@types/jest` вообще не были записаны в `package.json`: они лежали в `node_modules` от разовой установки, и свежий клон через `npm ci` не собрался бы. Закреплены как devDependencies. Сборка деплоя переведена на `tsconfig.build.json`, чтобы `.test.ts` больше не компилировались в `lib/` и не уезжали в прод.
- **`userDeleted`.** Auth-триггер, стирающий `/users/{uid}` со всеми subcollections через `recursiveDelete`, а затем блобы под `users/{uid}/`. Порядок именно такой: если упадёт Storage-фаза, осиротевшие блобы подберёт ночной `storagePhotoOrphanReaper`, а вот Firestore-документы без владельца не видит ни один сборщик. Единственная gen-1 функция в проекте — у v2 нет delete-триггера для Auth. Мотивация и разбор альтернатив — в `docs/cloud-functions.md`.
- **FX dead code.** Удалён `FirestoreFXService` и правило `/fx/{date}`. `FXSnapshotMapper` потерял Firestore-декодер вместе с единственным вызывающим и остался чистым ISO-хелпером — переименован в `FXISODate` (`parse` / `format`), потому что «маппер», который ничего не маппит, — это ровно та ложь, ради устранения которой долг и заводился.

---

**Previous update:** 2026-08-21 — закрыт **C101a — экран детали записи (read-only)**.

Дыра, найденная на смоуке фото: третий шаг визарда собирает фото, рейтинг и заметку, но ни одно из этих полей нигде не отображалось после сохранения, а тап по строке записи не делал ничего. Премиум-сплит при этом продаёт «несколько фото + заметки» — то, что нельзя посмотреть.

- Pure-core `RecordDetailPresentation` резолвит напиток/размер (system + custom), цену в исходной валюте, дату, место и фото-URL'ы. Фильтр фото строже, чем `URL(string:)`: с iOS 17 парсер принимает строки, которые загрузчик никогда не резолвит, и такой слот вечно крутил бы спиннер.
- `RecordDetailSheet` — фото-карусель (тап → полноэкранный просмотрщик с drag-to-dismiss), крупная цена в rounded-стиле нумпада, звёзды рейтинга, заметка, карта с адресом и переходом в Apple Maps, тихая сноска «Изменено …» по `updatedAt`.
- Открывается тапом по строке из всех четырёх поверхностей (Charts, день Календаря, шит пина, детали страны). Именно **sheet**, а не push: три из четырёх контейнеров сами живут в `.medium`-детенте, где фото-страница не помещается.
- `CalendarTabViewModel` / `GeoMapTabViewModel` получили `userDrinkSizeRepository` — без него кастомный размер («375 мл») показывался бы только в Charts.
- Редактирования тут намеренно нет — оно в C101b, вместе с круговоротом фотографий (`DraftPhoto` сегодня умеет только локальные JPEG-байты).

---

**Previous update:** 2026-08-21 — **Blaze разблокирован**, бэкенд впервые выкачен в прод.

- Оплата прошла (billing-аккаунт Kyrgyzstan, free trial $300/90 дней). Бюджет-алерт на $5 выставлен. **Напоминание: до истечения trial перевести аккаунт в полноценный pay-as-you-go, иначе платные сервисы отключатся.**
- Default Storage bucket создан в **`europe-west1`** — там же, где Firestore. Выбран не бесплатный US-регион сознательно: персональные данные (фото с геопривязкой) остаются в одной юрисдикции с базой, что сильно упрощает GDPR-раздел политики конфиденциальности в Phase 9. Цена — отсутствие free tier у Storage (единицы долларов в месяц на реальных объёмах).
- `storage.rules` задеплоены. `recordDeleted` + `storagePhotoOrphanReaper` (C37) задеплоены в `europe-west1`, `functions:list` совпадает с исходниками. Региона было два хардкода `us-central1` — v2 Firestore-триггер отказывается деплоиться, если регион функции не совпадает с регионом базы.
- `fxRefresh` и вся `functions/src/fx/` удалены: после C89.5 курсы тянутся клиентом с jsDelivr, `/fx/{date}` никто не читает.
- Политика очистки образов Artifact Registry — 3 дня (иначе контейнеры сборок копятся в счёт).
- Photo flow проверен вживую в тот же день: загрузка кладёт блоб по ожидаемому пути, удаление записи вычищает его через `recordDeleted`. Ветка Storage закрыта полностью.

---

**Previous update:** 2026-06-03 — закрыт **C100c — Map polish (контраст, trailing-колонка контролов, camera-follow, «твои места»)**.

**C100c — что сделано** (по 6 пунктам smoke-фидбека после C100b):

1. **Контраст (1+2).** Новый DS-атом `MapFloatingButton` (`.regularMaterial` + `appShadow(.strong)`, `.regular`/`.prominent` размеры) — заменил две приватные копии round-кнопки в `LocationDetailMapView` и `GeoMapTabView` (долг из C64 закрыт). Address card: `.regularMaterial` + radius 16 + `appShadow(.strong)`, subtitle поднят с `textSecondary` на `textPrimary` (как в step 2 визарда).

2. **«Choose nearby» (3).** Divider + вертикальный отступ отделяют кнопку от адреса (выбор пользователя — «spacing», без tinted-капсулы). Плюс `list.bullet` слева, счётчик вариантов и chevron справа. Пока POI грузятся и список пуст — на том же месте `ProgressView` + «Looking around…».

3. **Camera follow (4).** `selectPOI` снова бампает `cameraNudge` — явный пик из sheet'а двигает карту на выбранное место (в C100b карта стояла, и пин показывал не то, что заявляла карточка). Passive snap из `attemptSnapToPOI` камеру по-прежнему не трогает. Хардкод 800 м в recentre убран: `nudgeRegion(centeredOn:)` сохраняет текущий span, клампясь только при span > ~11 км.

4. **Раскладка контролов (5).** Search / zoom± / locate-me переехали из нижнего ряда в вертикальную колонку у правого края через `safeAreaInset(edge: .trailing, alignment: .bottom)`; address card — через `safeAreaInset(edge: .bottom)`. Побочный эффект и главная причина: MapKit-атрибуция (логотип + Legal) теперь автоматически поднимается над нашим chrome — до этого search-кнопка лежала прямо на логотипе (нарушение Maps guidelines). Верхний navbar по решению пользователя оставлен как есть.

5. **Тактильность + «живой» пин (6).** `.sensoryFeedback(.selection)` на acquiring-snap (не на потерю). Пин приподнимается на 4pt с усиленной тенью, пока камера движется (`onMapCameraChange(frequency: .continuous)`), под Reduce Motion — только тень.

6. **«Твои места» (6).** Pure-core `LocationDetailPOIPolicy.nearbyRecentPlaces` — берёт recents (`recentPlacesCap = 5`, тот же источник, что и search-sheet), оставляет только попавшие в текущий viewport, дедупит против MapKit-результатов по stable key, сортирует по дистанции, cap 5. Отдельная секция «Your places» в `NearbyPlacesSheet` (скрыта, когда пуста). `selectKnownPlace` работает офлайн — адрес берётся из сохранённого `Place`, без геокодера.

**Файлы созданы:** `Shared/DesignSystem/Components/Atoms/MapFloatingButton.swift`.

**Файлы изменены:** `LocationDetailMapView`, `LocationDetailMapViewModel` (`knownPlaces`, `nearbyKnownPlaces`, `selectKnownPlace`, camera nudge), `LocationDetailPOIPolicy` (+`nearbyRecentPlaces`, stable key для `Place`), `NearbyPlacesSheet` (две секции), `AddRecordViewModel.makeDetailMapViewModel` (прокидывает recents), `GeoMapTabView` (roundButton → DS-атом), `AddRecordMapPreview` + `AppIcon` (`pinDrop` токен вместо raw `"mappin"`), `Localizable.xcstrings` (3 ключа en/ru).

**Тесты:** +7 `LocationDetailPOIPolicyTests` (viewport-фильтр, сортировка, дедуп против MapKit, дедуп повторных визитов, cap, нулевой viewport, unnamed-place fallback), +2 `LocationDetailMapViewModelTests` (`nearbyKnownPlaces`, `selectKnownPlace`), обновлён `test_selectPOI_setsAddressAndHighlights` (теперь ждёт nudge). Full suite `** TEST SUCCEEDED **`.

**Manual smoke checklist:**

1. **Контраст.** AddRecord → тап по карте: адрес и кнопки читаются над светлыми и тёмными тайлами; тень отделяет карточку от карты.
2. **Колонка справа.** Search / + / − / locate-me столбиком у правого края; логотип Apple и «Legal» видны слева над карточкой и ничем не перекрыты.
3. **Zoom.** Приблизиться вплотную → выбрать место из sheet'а → карта переезжает, но масштаб сохраняется (раньше отбрасывало на 800 м).
4. **Choose nearby.** Кнопка визуально отделена, показывает число вариантов; в sheet'е сверху «Your places» (если рядом есть ранее сохранённое место), ниже «Nearby».
5. **Camera follow.** Выбор места из sheet'а двигает и карту, и пин — пин стоит поверх выбранной точки.
6. **Пин + хаптик.** Тянем карту — пин чуть приподнимается с тенью; при попадании на POI — короткий тик и адрес меняется на название заведения.
7. **Loading.** Первое открытие на новом месте: пока POI грузятся, в карточке «Looking around…».

**Pending:** smoke от user'а. После этого C100 (a/b/c) закрыт полностью.

---

**Previous update:** 2026-06-02 — закрыт **C100b — Map UX γ paradigm (centre-pin + nearby sheet + smart POI policy)**.

**C100b — что сделано:**

1. **Teardrop centre pin (3a).** `LocationDetailMapView` + `AddRecordMapPreview` — SF `mappin` tip-down + 6pt anchor dot at screen centre (replaces `mappin.circle.fill` blob that read misaligned).

2. **Dropped custom POI dots (3b).** Removed `ForEach(nearbyPOIs)` annotation layer from detail map. System map POIs remain; our cache feeds snap + sheet only.

3. **Auto-snap without camera jump (3c).** `attemptSnapToPOI` unchanged logic; `selectPOI` no longer bumps `cameraNudge` — sheet pick updates address/coords while map stays put.

4. **"Choose nearby" sheet (3d).** Address card shows `location.nearby.choose` when `nearbyPOIs.count > 0` (variant B — hidden when empty). New `NearbyPlacesSheet` — `.medium/.large` detent, sorted rows with distance + category glyph, tap → `selectPOI` + dismiss.

5. **Smart POI refetch (3e).** New pure-core `LocationDetailPOIPolicy.shouldRefetchPOIs` — refetch when pan > 30% of last half-span OR zoom delta ≥ 40%. Micro-pans reuse cache + re-run snap.

6. **POI cache merge (3f).** `LocationDetailPOIPolicy.mergePOIs` — union by stable key (name + rounded coords), prune outside `2×halfSpan`, cap 50.

**Файлы созданы:**
- `Features/Location/Domain/LocationDetailPOIPolicy.swift`
- `Features/Location/Presentation/NearbyPlacesSheet.swift`
- `CoffeeTests/LocationDetailPOIPolicyTests.swift` (7 tests)

**Файлы изменены:**
- `Features/Location/Presentation/LocationDetailMapViewModel.swift` — refetch gate, merge, `lastFetched*` tracking, `selectPOI` sans camera nudge
- `Features/Location/Presentation/LocationDetailMapView.swift` — teardrop pin, no POI layer, choose-nearby + sheet
- `Features/AddRecord/Presentation/AddRecordMapPreview.swift` — matching teardrop pin
- `CoffeeTests/LocationDetailMapViewModelTests.swift` — +5 tests (snap-no-camera, small/large pan refetch, merge, selectPOI nudge)
- `Shared/Resources/Localizable.xcstrings` — `location.nearby.choose`, `location.nearby.sheet.title` (en/ru)

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **` (full suite).

**Manual smoke checklist:**

1. **Detail map pin.** AddRecord → tap map preview → centre pin is teardrop with small dot at crosshair; pan map — pin stays fixed, address updates.
2. **No custom POI clutter.** Pan around a cafe district — no brand-coloured circles from us; system POIs may still show (MapKit default).
3. **Auto-snap.** Pan so pin lands on/near a cafe — address card should flip to venue name without map jumping.
4. **Choose nearby.** When POIs load, card shows "Not this place? Choose nearby" → sheet lists venues with distances → pick one → card updates, map does **not** fly away.
5. **POI stability.** Slight pan/zoom — nearby list should not flicker empty; large pan (>~30% viewport) refreshes list.
6. **AddRecord preview.** Step 2 map thumbnail uses same teardrop style.

**Итог:** закоммичено (`2f92bb3`); по итогам smoke'а часть решений пересмотрена в C100c (см. выше) — `selectPOI` снова двигает камеру, custom POI dots остались убранными.

---

**Previous update:** 2026-06-02 — закрыт **C100a.2 — Smoke-фолоу-ап после C100a.1** (4 проблемы из manual smoke).

**C100a.2 — что сделано:**

1. **Issue 1 — Currency flicker (RUB → EUR через долю секунды).** На Home / Calendar при первом auto-detect'е currency switching выглядит как мигание. Решение: SwiftUI animation на стороне View. `AddRecordView.priceSummary`, `AddRecordPriceInputSheet.currencyChip`, и `amountDisplay.symbol` получили `.contentTransition(.opacity) + .animation(.smooth(duration: 0.35), value: viewModel.draft.currencyCode)`. ViewModel остаётся чистым (без SwiftUI imports) — animation timing — это presentation concern. Под Reduce Motion смузинг автоматически отключается системой. Юзер всё ещё кратко видит старый код, но переход теперь читается как cross-fade refresh, а не как глитч.

2. **Issue 3 — Map / Locations long-press: place определяется по device GPS, а не по тапнутой точке.** Корень — в `autoDetectInitialPlaceIfNeeded()` была единая ветка, которая всегда дёргала `currentLocationProvider.currentCoordinates()`. Long-press flow передавал `prefill.coordinates` (тапнутая точка), но эти координаты использовались только для камеры карты, а place auto-detect'ился через GPS-радио → "Tokyo tap" превращался в "Paris (sim GPS) cafe". Решение: новая ветка в `autoDetectInitialPlaceIfNeeded()` — если `prefill.coordinates != nil && prefill.countryCode == nil`, используем prefill.coordinates как input для reverse-geocode'а, скипая GPS-радио целиком. Currency-swap (C100a.1) автоматически работает поверх этого — detected JP → JPY, и т.д. Дрожинков drink/size — это смарт-дефолтс из последнего record'а (через `homeVM.makeAddRecordViewModel` → `AddRecordSmartDefaults.seeded`), они и так применяются — если не подставляются, значит у юзера нет previous records (fresh account scenario, expected).

3. **Issue 4 — Step 2 indicator горит "incomplete" при заполненных date + place.** Корень — в `AddRecordDraft.invalidFields(now:registeredAt:)` сравнение `date < registeredAt` выполнялось на полном timestamp'е. Calendar tab нормализует `selectedDay` до `Calendar.startOfDay(for:)` (полночь дня), а `registeredAt = profile.createdAt` — это точный timestamp подписки (например, "сегодня 09:00"). Если юзер зарегистрировался утром и пытается добавить кофе на "сегодня" из Calendar → date = today midnight (00:00), registeredAt = today 09:00 → `date < registeredAt` → `.date` invalid → step 2 indicator пульсирует "incomplete". Решение: validation теперь сравнивает `Calendar.startOfDay(for: date) < Calendar.startOfDay(for: registeredAt)` — день-уровневое сравнение, как в Charts/Calendar period queries. "Same-day pick" всегда валиден независимо от времени регистрации.

4. **Issue 2 — Map / Countries (Sweden) — confirmed working** после C100a.1, фикс не нужен.

**Файлы изменены:**
- `Features/AddRecord/Domain/AddRecordDraft.swift` — day-level `registeredAt` сравнение в `invalidFields(now:registeredAt:)`.
- `Features/AddRecord/Presentation/AddRecordViewModel.swift` — `autoDetectInitialPlaceIfNeeded()` использует `prefill.coordinates` как input при long-press flow.
- `Features/AddRecord/Presentation/AddRecordView.swift` — `.contentTransition + .animation` на priceSummary currency.
- `Features/AddRecord/Presentation/AddRecordPriceInputSheet.swift` — то же на chip code + amountDisplay symbol.
- `CoffeeTests/AddRecordDraftTests.swift` — обновлён существующий day-boundary test (sub-day → multi-day) + 2 новых positive теста (today midnight valid, yesterday midnight valid).
- `CoffeeTests/AddRecordViewModelTests.swift` — обновлены 2 теста (canSubmit/submit boundary) на multi-day deltas.
- `CoffeeTests/AddRecordViewModelAutoDetectTests.swift` — переписан `runsWhenPrefillCarriesOnlyCoordinates` → `usesPrefillCoordinatesInsteadOfGPS_whenLongPressFlow` + новый `pollsGPS_whenNoPrefillCoordinates`.

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **` (full suite). ReadLints — clean.

**Manual smoke checklist (передаю user'у):**

1. **Issue 1 — Currency animation.** Профиль = Germany / RUB. Симулятор location = Paris (custom 48.857, 2.351). "+ Add coffee" с Home → step 1 numpad row "How much?" → currency должна **плавно cross-fade'нуться** RUB → EUR (~350ms), не дёрнуться. То же на Calendar tab.
2. **Issue 3 — Long-press flow.** Map tab → Locations mode → long-press где-нибудь далеко от sim location (например, Tokyo / Москва-центр). Sheet "Add coffee here" → tap "Add coffee". Step 2 должен показать reverse-geocoded **тапнутую точку** (Tokyo / Moscow), не Paris. Currency должна автоматически свапнуться (RUB → JPY / RUB остаётся для Москвы). Если сim location = Москва и tap'нул где-то в Центральной Москве — currency остаётся RUB (correct).
3. **Issue 4 — Step indicator.** Зарегистрировать тестовый аккаунт сегодня в любой час дня (или просто проверить с существующим). Calendar tab → tap "сегодня" → "+ Add coffee". На step 2 — date = "today", place = auto-detected. Step indicator: badge **2 должен быть filled** (gold, как 1 и 3), не hollow. Если pulse — значит баг ещё есть.
4. **Не сломали Country CTA.** Map tab → Countries → Sweden → "Add coffee in Sweden" → step 2 показывает Stockholm, currency SEK (как в C100a.1).

**Pending:** smoke от user'а → если OK, идём в C100b.

**Commit planned:** `C100a.2: smooth currency animation + long-press uses tapped coords + day-level registeredAt validation`.

---

**Previous update:** 2026-06-02 — закрыт **C100a.1 — Currency-follows-country + capital-as-prefill-place** (smoke-фолоу-ап после C100a, 2 inconsistencies замечены user'ом).

**C100a.1 — что сделано:**

1. **Auto-detect → currency follows detected country.** `AddRecordViewModel` теперь хранит `profileBaseCurrencyCode` отдельно от `seeded(...)` пути (где prefill.currencyCode уже мерджится). После успешного reverse-geocode'а в `autoDetectInitialPlaceIfNeeded()` — если `address.countryCode` есть И `draft.currencyCode == profileBaseCurrencyCode` (юзер не вмешивался) И `CurrencyCatalog.currency(forCountry:)` отдал валидный код — `draft.currencyCode` обновляется на детектированную валюту. Закрывает баг "RUB-профиль + Paris (симулятор) → RUB на Paris-cafe". Гейт `== profileBase` не клобберит manual-changes (юзер тыкнул JPY — auto-detect не отнимет).

2. **`CountryCapitalCoords` curated table.** Новый `Features/GeoMap/Domain/CountryCapitalCoords.swift`: namespace-enum + `Capital(name:coordinates:)` struct + `static let table: [String: Capital]` (~200 ISO entries, отсортированных alphabetically). Coverage: все UN members + HK / MO / PR / GU / XK; де-факто capitals для разногласных пар (Bolivia → La Paz, South Africa → Pretoria, Israel → Jerusalem — нейтрально через CLDR). Disputed без капитала (Western Sahara, Taiwan-как-страна) — `nil`. Точность ~5 decimals (≈ 1m), drawn from CLDR / GeoNames / Wikipedia. Lookup `capital(for:)` — case-insensitive ISO. `nil` ⇒ caller fallbacks на bbox-centroid.

3. **`GeoMapTabView.presentAddRecordForSelectedCountry` — capital primary, bbox fallback.** Логика:
   - **Сначала** — `CountryCapitalCoords.capital(for: iso)` (для 200 стран — capital coords).
   - **Если capital нет в таблице** — старый `CountryCentroid.boundingBoxCenter(of: geometry)` (загружает CountryGeometry через repo, как раньше).
   - **Если оба провалились** — `coordinates = nil` (degraded fallback).
   - Закрывает баг "Sweden bbox-centre в Балтийском море".

4. **`AddRecordPrefill.place` field.** Новое опциональное поле в prefill — `Location.Place?`. Пробрасывается из `GeoMapTabView` (capital → Place) → `RootView.makeGeoMapAddRecord` (мерджит в `initialDraft.place`) → `AddRecordViewModel(initialDraft:)`. `Place` строится из `(capital.name, capital.coordinates, "{capital}, {countryName}", capital.name as cityName, iso, fallbackPlaceTypeID)`. `countryName` через `Locale.current.localizedString(forRegionCode:)` — тот же idiom, что в `CountryDetailSheet`. C100a auto-detect-skip гейт остаётся: prefill.countryCode != nil → `autoDetectInitialPlaceIfNeeded()` early-returns, capital остаётся как stable seed (не подменяется реальным GPS).

**Файлы созданы:**
- `Features/GeoMap/Domain/CountryCapitalCoords.swift` (~210 LOC, ~6 KB compiled).
- `CoffeeTests/CountryCapitalCoordsTests.swift` (6 тестов).

**Файлы изменены:**
- `Features/AddRecord/Domain/AddRecordPrefill.swift` — `+ place: Location.Place?`.
- `Features/AddRecord/Presentation/AddRecordViewModel.swift` — `profileBaseCurrencyCode` storage + currency-swap clause в `autoDetectInitialPlaceIfNeeded()`.
- `Features/GeoMap/Presentation/GeoMapTabView.swift` — capital-first lookup в `presentAddRecordForSelectedCountry()` + Place-construction.
- `Features/App/Presentation/RootView.swift` — `makeGeoMapAddRecord` now folds `prefill.place` в `initialDraft`.
- `CoffeeTests/AddRecordPrefillTests.swift` — +3 теста (place field).
- `CoffeeTests/AddRecordViewModelAutoDetectTests.swift` — +5 тестов (currency-swap × 4 + capital-place-survives).

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **` для четырёх затронутых suites (50/50 ✓: AddRecordPrefillTests 13/13, AddRecordViewModelAutoDetectTests 14/14, CountryCapitalCoordsTests 6/6, LocationDetailMapViewModelTests 17/17). ReadLints — clean.

**Known debts (новые):**
- `c100a.1-capital-table-maintenance` — таблица 200 капиталов hardcoded в Swift; политические изменения (новые столицы / переименования) требуют ручного апдейта. Низкий приоритет: capitals меняются 1-2 раза в десятилетие.

**Manual smoke checklist (передаю user'у):**

1. **Issue 1 — Home / Calendar flow currency follows GPS.** Симулятор должен быть в Paris (Xcode → Features → Location → Paris) ИЛИ дефолтные Apple-coords. Профиль приложения = RUB. "+ Add coffee" с Home → step 2 определяет place как Paris cafe → numpad / currency picker должны показать **EUR** (не RUB). С Calendar tab → tap дату → "Add coffee" → то же самое. Если в симуляторе симулировать Russia (`Settings.app → Privacy → Location` или Xcode debug menu) → currency останется RUB.
2. **Issue 1 — manual currency override survives auto-detect.** Открыть AddRecord (не дожидаясь auto-detect — открыть сразу), быстро тапнуть currency picker → выбрать USD → дождаться auto-detect → currency должна остаться **USD**, не подмениться на EUR.
3. **Issue 2 — Sweden CTA opens at Stockholm.** Map tab → Countries mode → tap Sweden → "Add coffee in Sweden" → AddRecord step 2: address card должен сразу показывать **"Stockholm, Stockholm, Sweden"** (or similar) с реальной картой Стокгольма, **не пустую воду Балтийского моря**. Currency = SEK как раньше.
4. **Issue 2 — другие страны.** Повторить 3 для Norway (Oslo), Italy (Rome), Brazil (Brasília), USA (Washington), Russia (Moscow). Все должны открывать столицу.
5. **Issue 2 — fallback for missing-country.** Если в таблице нет какой-то редкой страны (нет в `mustHave` smoke-list — например, BV / IO / GS) — `capital(for:)` вернёт nil → код упадёт на bbox-centre. Ничего не должно крашиться, просто как до C100a.1.
6. **Не сломали long-press flow.** Pins mode → long-press на пустом месте → "Add coffee here" → place определяется через GPS auto-detect (старое поведение).

**Pending:** smoke от user'а → если OK, идём в C100b (γ paradigm: teardrop pin + drop POI dots + nearby-places sheet + smart fetch policy).

**Commit planned:** `C100a.1: currency-follows-country + capital-as-prefill-place`.

---

**Previous update:** 2026-06-02 — закрыт **C100a — Map UX overhaul, часть 1: Country prefill + offline-tolerant Select** (post-Phase 8.5 hotfix, 2 баг-репорта из manual smoke C99).

**C100a — что сделано:**

1. **AddRecordPrefill расширен.** Добавлены два опциональных поля рядом с существующим `coordinates`: `countryCode: String?` (ISO-3166-1 alpha-2) и `currencyCode: String?` (ISO-4217 alpha-3). Существующие call-сайты (long-press на пустой карте) продолжают передавать только `coordinates: ...` — оба новых поля nilable с дефолтом nil. Equatable conformance автоматически покрывает новые поля.

2. **GeoMap → Country detail "Add coffee" CTA seed'ит валюту.** `GeoMapTabView.presentAddRecordForSelectedCountry()` теперь после resolve'а centroid'а извлекает валюту через существующий `CurrencyCatalog.currency(forCountry:)` (тот же путь, что использует `ProfileSetupViewModel`) и складывает в prefill: `AddRecordPrefill(coordinates: centroid, countryCode: normalisedISO, currencyCode: currencyCode)`. Если страна не найдена в catalog'е (некорректный ISO) — currencyCode остаётся nil, fallback на профильную валюту, без crash'а.

3. **AddRecordViewModel.init принимает `prefill: AddRecordPrefill?`.** `prefill?.currencyCode` подаётся в `seeded(...)` как `defaultCurrencyCode` — explicit draft.currencyCode > prefill.currencyCode > profile default (caller-set draft всегда выигрывает). `HomeViewModel.makeAddRecordViewModel` пробрасывает prefill дальше; `RootView.makeGeoMapAddRecord` теперь forward'ит **полный** prefill, а не только `coordinates`.

4. **Auto-detect skip when prefill carries countryCode.** `autoDetectInitialPlaceIfNeeded()` — early return, если `prefill?.countryCode != nil`. Логика: пользователь явно выбрал страну в Countries-mode, и тихо reverse-geocode'ить его GPS-локацию (которая в другой стране) — это silent corruption "Add coffee in Italy" → cafe в Берлине. Long-press flow (только `coordinates`, без countryCode) auto-detect продолжает работать.

5. **LocationDetailMap — Select без resolved address.**
   - `canSelect`: было `address != nil && !isGeocoding` → стало `!isGeocoding && (address != nil || geocodingError != nil)`. До первого `start()` остаётся false (нет ни результата, ни ошибки), кнопка не включается; во время in-flight геокода — false; после settle'а в любую сторону — true.
   - `select()`: на error-пути строит `Place` с deterministic `"%.5f, %.5f"` адресом из координат и nil city/country/name. Place'у достаётся placeTypeID из form'ы (snapped POI category только если был snap). Пользователь сохраняет запись, а адрес может позже поправить через record-detail.
   - `retryGeocode()` — публичный метод: clears `geocodingError` + `scheduleGeocode(for: coordinates, immediate: true)`. Idempotent, в-flight retry cancel'ится через ту же `geocodeTask?.cancel()`-логику.

6. **Inline Retry в address card.** `LocationDetailMapView.addressCard` рендерит компактный `Button("location.action.retry")` справа в той же HStack, где title — только когда `geocodingError != nil && !isGeocoding`. Использует уже существующие L10n ключи (`location.action.retry` + `location.address.error`) — новых строк не понадобилось.

**Файлы изменены:**
- `Features/AddRecord/Domain/AddRecordPrefill.swift` — +2 поля + расширенная док.
- `Features/AddRecord/Presentation/AddRecordViewModel.swift` — prefill в init + currency seed + auto-detect early-exit.
- `Features/Home/Presentation/HomeViewModel.swift` — `makeAddRecordViewModel` принимает + пробрасывает prefill.
- `Features/App/Presentation/RootView.swift` — `makeGeoMapAddRecord` forwards full prefill (не только coords).
- `Features/GeoMap/Presentation/GeoMapTabView.swift` — `presentAddRecordForSelectedCountry` derives currency из CurrencyCatalog.
- `Features/Location/Presentation/LocationDetailMapViewModel.swift` — `canSelect` reshape + `select()` coords-fallback + `retryGeocode()`.
- `Features/Location/Presentation/LocationDetailMapView.swift` — inline Retry button в address card.
- `CoffeeTests/AddRecordPrefillTests.swift` — +4 теста на новые поля.
- `CoffeeTests/AddRecordViewModelAutoDetectTests.swift` — +5 тестов: skip-on-countryCode, run-on-coords-only, currency seed (3 ветки).
- `CoffeeTests/LocationDetailMapViewModelTests.swift` — +2 теста: error-fallback Place + retry-recovery (через stateful inline mock).

**Build + tests:** `** BUILD SUCCEEDED **`. `** TEST SUCCEEDED **` — `AddRecordPrefillTests` 10/10 ✓, `AddRecordViewModelAutoDetectTests` 12/12 ✓, `LocationDetailMapViewModelTests` 17/17 ✓. ReadLints — clean.

**Known debts (новые):** none. C100a полностью закрыт.

**Manual smoke checklist (передаю user'у):**

1. **Country CTA prefill — валюта.** Открыть `Map` tab → переключиться на mode `Countries` → tap по любой стране (например, Германия). На детали-sheet'е tap "Add coffee in Germany" → AddRecord wizard должен открыться **уже на EUR** (а не на профильной валюте, если профиль USD/RUB). Проверить numpad header "EUR" + currency-pill в numpad подсветить.
2. **Country CTA prefill — скип auto-detect.** Из той же Add-flow в Германии (вы физически в другой стране): step 2 (place picker) должен открываться **на bbox-центре Германии** и **не подменять place** на ваш реальный cafe. Address card может быть пустым (зависит от того, есть ли геокодер по centroid'у) — это OK.
3. **Long-press flow — auto-detect не сломан.** Map tab → mode `Pins` → long-press где-нибудь в карте → "Add coffee here" → AddRecord должен **сам определить ваш place** (если permissions OK) — это старое поведение, не должно регрессировать.
4. **Offline geocode — Select работает.** Включить airplane mode → "+ Add coffee" с Home → step 2 откроется без интернета: address card покажет "Couldn't load address" + появится **Retry**-кнопка справа. **Select** должен быть enabled (а не disabled, как раньше). Tap Select → place сохраняется как координатная строка ("51.51250, -0.12400" или похожее). Отключить airplane mode → step 2 → tap **Retry** → address подтянется.
5. **Геокод в работе — Select disabled.** Открыть step 2 при медленном интернете (или на симуляторе с `Network Link Conditioner`). Пока крутится spinner и показано "Loading address..." — Select должен быть disabled. Как только settle'нется (с результатом или с ошибкой) — становится enabled.

**Pending:** smoke от user'а → если OK, идём в C100b (Map UX γ paradigm: teardrop pin + drop POI dots + nearby-places sheet + smart fetch policy).

**Commit planned:** `C100a: AddRecord country prefill + offline-tolerant Select`.

---

**Previous update:** 2026-06-01 — закрыт **C99 — Welcome v2: 5 animated pages** (Phase 8.5 финальный C-чекпоинт перед wrap-up).

**C99 — что сделано:**

1. **Domain reshape.** `WelcomePage` модель переписана: вместо `icon: AppIcon + tint: Color` теперь `kind: WelcomePageArtwork + tint`. Новый flat enum `WelcomePageArtwork` — 5 cases (`.cupsStack` / `.globe` / `.donutChart` / `.medals` / `.privacyLock`). Switch dispatch в `WelcomePageView` — компилятор enforce'ит exhaustiveness, добавление 6-й страницы = 1 case + 1 switch arm. `Equatable + Sendable + Hashable` — для round-trip через `TabView(selection:)` и тест-фикстур. `WelcomeStateMachine.defaultPages` развёрнут с 3 → 5 страниц с новыми L10n ключами (`welcome.page.cups.*`, `.globe.*`, `.donut.*`, `.medals.*`, `.privacy.*`).

2. **5 hero artwork views** в `Features/Welcome/Presentation/Artwork/` — каждый self-contained SwiftUI view, ~260×260pt, owns свой `TimelineView(.animation)` + Reduce Motion fallback (статичная финальная композиция):
   - `WelcomeCupsStackArtwork` — 3 cup glyphs (`cup.and.heat.waves.fill`) staggered springs (delays 0.10 / 0.22 / 0.34s) + 3 пар-частицы (steam wisps), gradient brand-primary → 0.75 fill, drop-shadow brand-tinted.
   - `WelcomeGlobeArtwork` — `globe.europe.africa.fill` 180pt + slow rotation (~6°/sec) tied к wall-clock + 5 hand-curated pulsing pin-dots (Europe / Africa / Americas / SE Asia / N America), per-pin phase shift для continuous twinkle.
   - `WelcomeDonutChartArtwork` — donut с 5 brand-coloured arcs (`Color.app.DrinkAccent.{latte/espresso/cappuccino/americano/mocha}`), weights 0.32 / 0.24 / 0.18 / 0.14 / 0.12 (intentionally asymmetric — равные пятые читаются как stock placeholder). Sequential sweep через `animationProgress * arcCount` cursor. Centre label — rounded percentage `0% → 100%` с `monospacedDigit + .contentTransition(.numericText)` + L10n key "Cups" / "Чашки" под цифрой.
   - `WelcomeMedalsArtwork` — gold/silver/bronze podium (gold middle 112pt + tallest, silver left 92pt, bronze right 80pt), per-medal halo blur 18pt + brand-accent fill, 8 deterministic xorshift32 sparkle/dot particles (seed = `0xC0FFEE` — pun на product), reuse'ит частицу-pattern из `UnlockCelebrationView`.
   - `WelcomePrivacyLockArtwork` — `lock.open.fill` → `lock.shield.fill` flip 600ms после appear (sells "secured" action), 2 concentric pulsing halo-rings (180pt + 240pt, anti-phase), brand-primary gradient fill.

3. **Per-page subtle background tint** в `WelcomePageView` — radial gradient `tint.opacity(0.07) → clear` за hero. Каждый swipe ощущается как смена настроения, без давления на title text. Apple Setup Assistant idiom для "What's New in iOS X".

4. **Replay-on-revisit.** `WelcomeView.pager` передаёт `isActive: index == state.currentIndex` в каждый `WelcomePageView`; внутри view'а hero-artwork wrapped в `Group { ... }.id(isActive ? "active-\(page.id)" : "inactive-\(page.id)")`. SwiftUI rebuild'ит artwork view при flip'е isActive — `.onAppear` re-fires, entrance-анимация replay'ится. Без этого `TabView(.page)` carousel pre-renders neighbour pages → их `.onAppear` fires до того, как user их видит, и все последующие visits ловят static end-state.

5. **L10n** — добавлены 11 welcome ключей × 2 lang (`welcome.artwork.donut.centre` + 5 `welcome.page.{cups/globe/donut/medals/privacy}.title` + 5 `welcome.page.{cups/globe/donut/medals/privacy}.description`). Удалены 6 устаревших (`welcome.page1..3.title/description`). Новые copy в cosy-coffee tone: "Your coffee, captured." / "Coffee, around the world." / "Discover your taste." / "Earn moments worth keeping." / "Your coffee, your data." (en + ru).

6. **DEBUG reset welcome flag.** В `SettingsTabView.developerSection` добавлен `resetWelcomeRow` (#if DEBUG only) — destructive button с `confirmationDialog` ("Reset" / "Cancel") + post-reset `.alert` ("Welcome reset — quit and reopen the app"). Использует `UserDefaultsWelcomeCompletionStore().reset()` inline (без расширения конструктора `SettingsTabView`). Restart-required pattern идентичный Force Premium toggle. +7 L10n ключей (`settings.developer.resetWelcome.row/.subtitle/.confirm.{title/message/action}/.done.{title/message}`).

7. **Tests** — `WelcomeStateMachineTests.test_defaultPages_produceFivePagerInstance` обновлён под 5 страниц (порядок `kind`'ов guard'ится против copy/paste reorder'а). Helper `makePages(_:)` переписан под новый API (`kind` cycle через все 5 cases вместо `icon: .tabHome`). Все 9 тестов state machine'а — зелёные.

8. **Snapshot-тесты убраны.** `CoffeeTests/WelcomeViewSnapshotTests.swift` + 3 baseline'а удалены. Welcome v2 артворки animation-driven (springs / TimelineView / 600ms lock-engage delay) → pixel-equal snapshots inherently flaky. SwiftUI `\.accessibilityReduceMotion` read-only из public API → нельзя инжектнуть в тесты без plumbing'а override-mode сквозь все 5 артворков. Решено: layout-correctness покрывается `#Preview` блоками (по 1 на каждый артворк) + manual smoke per workflow rule. Если позже захотим pixel-baseline тесты, проще сделать через custom `.environment(\.welcomeArtworkStaticMode, true)` env key.

**Файлы созданы:**
- `Features/Welcome/Presentation/Artwork/WelcomeCupsStackArtwork.swift`
- `Features/Welcome/Presentation/Artwork/WelcomeGlobeArtwork.swift`
- `Features/Welcome/Presentation/Artwork/WelcomeDonutChartArtwork.swift`
- `Features/Welcome/Presentation/Artwork/WelcomeMedalsArtwork.swift`
- `Features/Welcome/Presentation/Artwork/WelcomePrivacyLockArtwork.swift`

**Файлы изменены:**
- `Features/Welcome/Domain/WelcomePage.swift` — model rebuild + `WelcomePageArtwork` enum.
- `Features/Welcome/Domain/WelcomeStateMachine.swift` — `defaultPages` 3 → 5.
- `Features/Welcome/Presentation/WelcomeView.swift` — `isActive` thread-through.
- `Features/Welcome/Presentation/WelcomePageView.swift` — switch dispatch + per-page bg tint + `.id` rebuild.
- `Features/Settings/Presentation/SettingsTabView.swift` — DEBUG reset welcome row + alerts.
- `Shared/Resources/Localizable.xcstrings` — −6 (page1..3) + 18 keys (11 welcome + 7 debug-reset).
- `CoffeeTests/WelcomeStateMachineTests.swift` — 5-pages assertion + helper update.

**Файлы удалены:**
- `CoffeeTests/WelcomeViewSnapshotTests.swift` (+ 3 baseline PNG в `__Snapshots__/WelcomeViewSnapshotTests/`).

**Build + tests:** `** BUILD SUCCEEDED **` (warnings — pre-existing Sendable-конверсии и Crashlytics dSYM, не C99-related). `** TEST SUCCEEDED **` для `WelcomeStateMachineTests` (9/9 ✓). ReadLints — clean.

**Known debts (новые):**

- `c99-no-pixel-snapshot-tests` — снапшот-тесты `WelcomeView` удалены из-за анимационной flakiness (`\.accessibilityReduceMotion` read-only). Подменить можно через custom `EnvironmentKey` для force-static-mode + per-артворк honor'инг — ~30 LOC. Не блокирует, низкий приоритет: визуальные регрессии лучше ловятся manual smoke.
- `c99-haptic-on-welcome-cta` — Apple Setup Assistant дёргает `.success` notification haptic при tap'е на финальный "Get started". Не реализовано в C99 чтобы не разращивать scope; кандидат на полировочный шаг (1 LOC `sensoryFeedback`).

**Открытые решения:** none new.

**Manual smoke checklist (передаю user'у):**

1. **Welcome flow first-launch** — запустить с чистым UD (`Settings.app → Coffee → Reset welcome`, или DEBUG reset row). Welcome screen должен показать **5 страниц** с анимированными артворками: чашки → глобус → пончик → медали → замок. Каждый артворк со своим entrance-анимацией.
2. **Skip button** — на pages 1-4 кнопка "Skip" в правом верхнем углу. На page 5 (privacy) skip ИСЧЕЗАЕТ, появляется "Already have an account?" внизу под "Get started".
3. **Swipe forward + back** — назад на page 1, потом снова вперёд: артворк должен **проиграть entrance-анимацию заново** (replay-on-revisit). Без этого видим только static end-state.
4. **Per-page bg tint** — при свайпе слегка меняется фоновый radial wash (amber для cups/privacy, secondary для globe, accent для donut/medals). Должно ощущаться как "новое настроение", не как мерцание.
5. **Reduce Motion** — `Settings.app → Accessibility → Motion → Reduce Motion ON`, перезапустить welcome. Все 5 артворков должны быть **в финальном состоянии без анимаций** (lock сразу закрыт, donut на 100%, медали на месте, sparkles исчезают, halos статичны). Layout остаётся читаемым.
6. **Get Started flow** — на page 5 tap "Get started" → роут на sign-up. После завершения flow'а welcome больше не показывается на следующих launch'ах.
7. **DEBUG reset welcome** — Settings → Developer → "Reset welcome screen" → confirmation dialog (destructive "Reset" + "Cancel") → done alert ("Quit and reopen the app to see the welcome flow."). Quit + reopen → welcome снова с page 1.
8. **L10n** — переключить язык на русский (Settings → Coffee → Language → Русский), reset welcome → проверить что все 5 заголовков и подписей на русском.

**Closes C99 + закрывает Phase 8.5 scope. Pending: фактический ручной smoke от user'а перед стартом Phase 8.5 wrap-up (`Phase 8.5 wrap-up` todo: обновить phase-plan.md, закрыть все 25 баг-id, подготовиться к Phase 9 spec session).**

**Commit planned:** `C99: Welcome v2 — 5 animated pages + DEBUG reset`.

---

**Previous update:** 2026-06-01 — закрыт **C98.1** (post-C98 polish, 2 точки) + **C98.1 v2** (toast offset re-bump после manual smoke) + **fix(c96): location-race** (1 точка).

**C98.1 — что сделано:**

1. **SaveCelebrationHost — toast position fix (v1 → v2).** Path:
   - **v1:** `padding(.bottom, AppSpacing.xl)` (24pt) → `AppSpacing.huge + AppSpacing.lg` (80pt). Math на бумаге давал ~8pt зазора над AppButton.primary(.large) sticky CTA на Home / Calendar.
   - **v2 (после manual smoke от user'а):** обнаружено что `safeAreaInset(.bottom)` на каждом tab'е НЕ propagate'ится до root-level overlay'а, где живёт `SaveCelebrationHost` → toast'у была видна только tab-bar safe area, и 8pt margin исчезал визуально под 56pt CTA-pill'ом. Bumped to `AppSpacing.huge * 2` = 128pt: 56 (button) + 16 (CTA bottom-padding) + 56 (визуальный зазор). На вкладках без CTA (Charts / GeoMap / Settings) toast просто плавает чуть выше tab bar'а — Apple notification-banner / CarPlay alert idiom.
2. **Deletion toast.** `SaveCelebrationCoordinator.recordDeleted()` — emits "Removed." toast (static copy, no rotation, no cup count, trash glyph + textSecondary fill). `SaveToastPayload` получил `Variant: .saved | .deleted` (default `.saved` для backwards-compat). `SaveToastView` switch'ит icon (`checkmark.circle.fill` / `trash.fill`) + background fill (`brandPrimary` / `textSecondary`) + a11y label по variant'у. Wire-up: HomeViewModel / ChartsViewModel / CalendarTabViewModel / GeoMapTabViewModel получили optional `onRecordDeleted: (@MainActor () -> Void)?` init param, dispatch'ат после successful `recordRepository.delete(...)`. В `MainTabViewModels.make` решён chicken-and-egg loop (coord капчурит `homeVM.records`, VMs нуждаются в coord'е до своего init'а) через `_DeletionHookHolder` — `@MainActor final class { var fire: () -> Void = {} }`. Закрытие, переданное VMs, читает `holder.fire()` lazily; после построения coord'а `holder.fire = { [weak coord] in coord?.recordDeleted() }`.
3. **L10n** — 2 новых ключа: `save.toast.deleted` ("Removed." / "Удалено."), `save.toast.deleted.a11yLabel` ("Record removed" / "Запись удалена").
4. **Тесты (+3)** — `test_recordDeleted_emitsDeletedToast` (variant + key + flags), `test_recordDeleted_doesNotConsumeRotationIndex` (delete не bump'ает counter, который driv'ит save-toast variants), `test_recordDeleted_overridesPriorMilestone` (delete после milestone заменяет visible event на deleted-toast).

**fix(c96): location-race — что сделано:**

`Features/Location/Platform/LiveCurrentLocationProvider.swift` — fix'нут pre-existing race на AddRecord auto-detect:

- **Симптом:** Юзер dismiss'ает AddRecord до того, как `CLLocationManager` доставит fix → continuation leak'ается в `pendingContinuations`. Re-open AddRecord в течение 10s coalesc'ится на тот же in-flight request. Когда timeout первого request'а fires (10s от первого open'а), `failPending(.timedOut)` ronon'ит и dead caller'а, и брutto-нового live caller'а — second AddRecord видит `.timedOut`, draft.place=nil, "Add" кнопка disabled. User не мог поймать паттерн (зависел от dismiss-reopen timing).
- **Fix:** `withCheckedThrowingContinuation` обёрнут в `withTaskCancellationHandler`. Каждый `currentCoordinates()` call получает `let callID = UUID()`. `pendingContinuations: [Pending]` где `Pending = (id: UUID, continuation: CheckedContinuation)` — позволяет evict'ить exact dead caller'а без побочки на остальных. `cancelPending(id:)` resum'ит targeted continuation с `CancellationError`, и **если queue empties — cancel'ит `requestTimeoutTask`**. Re-open после full cancel получает свежий 10s window. Race между `onCancel` (instant cancel до MainActor hop'а) и `startRequestOnMain` решён через `cancelledIDs: Set<UUID>` — `startRequestOnMain` consults set и short-circuit'ит, если id уже cancelled.

**Файлы изменены:**

- `Features/Celebrations/Presentation/SaveCelebrationHost.swift` — toast bottom padding bumped.
- `Features/Celebrations/Presentation/SaveCelebrationCoordinator.swift` — `SaveToastPayload.Variant` enum + `recordDeleted()` метод.
- `Features/Celebrations/Presentation/SaveToastView.swift` — variant switching на icon/fill/a11y; preview "deleted".
- `Features/Home/Presentation/HomeViewModel.swift` — `onRecordDeleted` storage + init param + `deleteRecord(id:)` dispatch.
- `Features/Charts/Presentation/ChartsViewModel.swift` — same pattern.
- `Features/Calendar/Presentation/CalendarTabViewModel.swift` — same.
- `Features/GeoMap/Presentation/GeoMapTabViewModel.swift` — same.
- `Features/App/Presentation/RootView.swift` — `_DeletionHookHolder` + late-bind для break'а chicken-and-egg cycle'а.
- `Shared/Resources/Localizable.xcstrings` — 2 ключа.
- `CoffeeTests/SaveCelebrationCoordinatorTests.swift` — +3 теста.
- `Features/Location/Platform/LiveCurrentLocationProvider.swift` — per-id cancellation + timeout cleanup.

**Build + tests:** `** BUILD SUCCEEDED **` + полный затронутый suite зелёный (HomeViewModel / ChartsViewModel / CalendarTabViewModel / GeoMapTabViewModel / SaveCelebration* / AddRecordViewModelAutoDetect / CurrentLocationProviderMock — всё ✓).

**Known debts:**

- `c98.1-no-live-test-for-location-race` — race наблюдается только end-to-end (CLLocationManager + UI dismiss). Юнит-тест требовал бы либо XCTest на главную iso'd actor, либо переархитектуру под inject'ed `CLLocationManager`-protocol. Защищены manual smoke + `withTaskCancellationHandler` контракт от Apple. Потенциальный follow-up — обернуть `CLLocationManager` в protocol и написать integration test на provider'е.
- `c98.1-deletion-toast-no-undo` — "Removed." toast прошый ack без undo affordance. Per-product это нормально (delete уже подтверждается dialog'ом), но если позже захотим Apple-style "Undo" pill — toast'у нужен будет CTA slot.
- `c98.1-toast-host-per-tab` — `SaveCelebrationHost` сейчас живёт в root-level `.overlay` на `MainAuthenticatedShell` и не видит per-tab `safeAreaInset(.bottom)` (Home/Calendar Add-CTA, AddRecord wizard's bottomBar). Hard-coded 128pt offset работает, но архитектурно правильнее — рендерить host **внутри** каждой вкладки через shared view modifier (`.toastOverlay(coordinator:)`) чтобы SwiftUI safe-area resolution сама толкала toast вверх над любым per-tab inset'ом. Cost: ~60 LOC, переписывание `RootView` overlay block'а + добавление modifier'а в Home/Charts/Calendar/GeoMap/Settings tab views. Не блокирует, можно сделать в любой полировочный заход.

**Открытые решения:** none new.

**Manual smoke checklist (передаю user'у):**

1. **Toast position** — Home tab, save новый record → toast должен сидеть **clearly выше** "Add coffee" pill'а, без визуального merge.
2. **Deletion toast** — swipe-to-delete на любой record (Home, Charts records sheet, Calendar day-detail, GeoMap pin/country sheet) → "Removed." toast снизу, trash glyph, neutral grey fill, ~1.8s.
3. **Location-race** — open AddRecord, **dismiss до того как покажется адрес** (≤2s после open'а, пока auto-detect ещё крутится), сразу re-open AddRecord. На второй раз адрес должен подтянуться корректно (раньше — не подтягивался, "Add" оставался disabled).
4. **Save-then-delete** — save record (toast), сразу же swipe-delete тот же record → второй toast "Removed." должен заменить первый, не суммироваться.
5. **VoiceOver** — trigger deletion toast, проверить произношение ("Record removed").

**Closes C98.1 + fix(c96): location-race. Pending: фактический ручной smoke от user'а перед стартом C99.**

**Two commits planned:** `C98.1: post-save celebration polish (toast position + deletion toast)` + `fix(c96): location-race in LiveCurrentLocationProvider`.

---

**Previous update:** 2026-06-01 — closed **C98** post-save celebration system. Каждый успешный save теперь получает **ровно одну** визуальную реакцию: silent toast с rolling-counter'ом (~95% сейвов) или milestone-overlay (~2-5% — 6 категорий: firstCup / cupTotal / streak / countryNew / placeNew / currencyNew / expensive). Pure-core evaluator в `Features/Celebrations/Domain` + `@Observable` coordinator + два thin SwiftUI view'ера. Wired в три entry point'а AddRecord (Home, Calendar, GeoMap). Achievement-unlock overlay (C85) z-order'ится поверх save-celebration'а — никогда не пересекаются.

**Что сделано:**

1. **Domain layer (pure-core).** `Features/Celebrations/Domain/`:
   - `SaveMilestone` enum (7 cases). Stable IDs (`firstCup`, `cupTotal:100`, `streak:7`, `country:5`, `place:10`, `currency:3`, `expensive:2026-06`) — детерминированные на-disk ключи, защищены от enum reorder'а.
   - `SaveMilestoneEvaluator.evaluate(...)` — single highest-priority milestone из множества кандидатов на save. Ladder'ы: cupTotal {10, 50, 100, 250, 500, 1000, 2000, 5000}, streak {7, 14, 30, 60, 100, 365}, country {1, 5, 10, 25}, place {1, 10, 50}, currency {1, 3, 5, 10}. Expensive — price ≥ 2× same-currency median, sample ≥ 10. Stable-ID filter + locale-aware streak day-counting.
   - `SaveMilestoneStore` protocol + `UserDefaults`-backed prod / `InMemory` test impls. Per-user keying (`celebrations.saveMilestones.<userID>.firedIDs` + `.rotation`). Идентично shape'у `UnlockEventStore` (C85).
   - `SaveToastCopyCatalog` — pure rotation picker, 8 hand-ordered variants (4 с `%lld` cup count, 4 free-form). Modulo-cycle гарантирует "8 saves подряд = 8 разных copy variants".

2. **Presentation layer.** `Features/Celebrations/Presentation/`:
   - `SaveCelebrationCoordinator` (`@Observable @MainActor`) — single mutator of `visibleEvent`. Defensively appends `newRecord` в history snapshot если observeAll-stream ещё не emit'нул его (race-condition между Firestore write resolve и snapshot listener tick).
   - `SaveToastView` — bottom-anchored pill, brand-primary fill. Cup-count variant'ы анимируются через `.contentTransition(.numericText(value:))` + `.monospacedDigit()` — Apple Find My distance idiom. 1.8s display + 0.55s snappy roll + 0.08 extra bounce. `sensoryFeedback(.success, trigger:)` для light haptic. Reduce Motion → counter снаружи без spring, `.identity` вместо numeric transition.
   - `SaveMilestoneOverlay` — top-anchored 340×200pt card, `LinearGradient(brandPrimary → brandSecondary)` + 60pt brand-accent disc + per-category SF symbol (`cup.and.heat.waves.fill` / `medal.fill` / `flame.fill` / `globe.europe.africa.fill` / `mappin.and.ellipse` / `dollarsign.circle.fill` / `crown.fill`). 6-particle sparkle drift через `TimelineView(.animation)` (упрощённая версия `UnlockCelebrationView.sparkleLayer`). Spring entrance 0.85→1.0, 2.8s auto-dismiss, tap-to-dismiss. Reduce Motion fallback — 6 static sparkle glyphs around card perimeter, opacity-only entrance.
   - `SaveCelebrationHost` — glue view, switch'ит payload и применяет правильные анchor + transition (toast: bottom + `.move(.bottom).opacity`; milestone: top + asymmetric scale-in/opacity-out).

3. **Wire-up.**
   - `ServiceContainer.saveMilestoneStore` — UD-backed prod, in-memory preview. Mirrors `unlockEventStore` injection point.
   - `MainAuthenticatedShell` (RootView) — `vms.saveCelebrationCoordinator` поверх MainTabView через два независимых `.overlay { ... }` модификатора. Save-overlay добавлен **первым** (нижним по z-order), unlock-celebration — **вторым** (верхним) — Apple Health "ring closed + trophy earned" stack pattern.
   - `MainTabViewModels.make` — coordinator captured `homeVM.records` + `user.id`; единый `onSubmittedHook` передан в `makeCalendarAddRecord` + `makeGeoMapAddRecord` factory closures.
   - `HomeView.startAddRecord` — `onSubmitted` invokes `saveCoord.recordSaved(saved, achievementUnlockPending: !homeVM.celebrationQueue.isEmpty)`.

4. **L10n.** ~24 ключа в `Localizable.xcstrings` (en + ru): 8 toast copy variants + 7 milestone headline + 7 milestone body + 1 a11y label + 1 a11y hint. Headlines tracked-uppercase (First Sip / Milestone / On a Streak / Explorer / New Spot / Globetrotter / Treat Yourself + рус. эквиваленты). Body lines с `%lld` substitution для динамических чисел.

**Тесты (все зелёные):**
- `SaveMilestoneEvaluatorTests` (15) — firstCup, cupTotal exact-threshold + между порогами, streak с consecutive days + gap, countryNew first / repeat, placeNew, currencyNew distinct, expensive ≥ 2× median + sample < 10, priority cupTotal > country, fired-filter exclusion + countryNew fallback, nil-country, stableID determinism.
- `SaveMilestoneStoreTests` (5) — fresh load, mark/union, per-user isolation, rotation index increment + per-user, UD shape sorted-array.
- `SaveCelebrationCoordinatorTests` (6) — milestone fire on non-nil evaluator, toast on nil, achievement-pending suppression, dismiss clears, rotation advances, milestone marked persists across re-evaluations.
- `SaveToastCopyCatalogTests` (3) — 8 distinct keys, wrap modulo, 4-of-8 cupCount flag balance.

**Файлы созданы:**
- `Features/Celebrations/Domain/SaveMilestone.swift`
- `Features/Celebrations/Domain/SaveMilestoneEvaluator.swift`
- `Features/Celebrations/Domain/SaveMilestoneStore.swift`
- `Features/Celebrations/Domain/SaveToastCopyCatalog.swift`
- `Features/Celebrations/Presentation/SaveCelebrationCoordinator.swift`
- `Features/Celebrations/Presentation/SaveToastView.swift`
- `Features/Celebrations/Presentation/SaveMilestoneOverlay.swift`
- `Features/Celebrations/Presentation/SaveCelebrationHost.swift`
- `CoffeeTests/SaveMilestoneEvaluatorTests.swift`
- `CoffeeTests/SaveMilestoneStoreTests.swift`
- `CoffeeTests/SaveCelebrationCoordinatorTests.swift`
- `CoffeeTests/SaveToastCopyCatalogTests.swift`

**Файлы изменены:**
- `Features/App/Domain/ServiceContainer.swift` — `saveMilestoneStore` property + init param + live/preview wiring.
- `Features/App/Presentation/RootView.swift` — `MainTabViewModels.saveCelebrationCoordinator` + `onSubmittedHook` + double `.overlay` z-order layering.
- `Features/App/Presentation/MainTabView.swift` — `saveCelebrationCoordinator` thread-through param.
- `Features/Home/Presentation/HomeView.swift` — `saveCelebrationCoordinator` init param + `presentAddRecord()` `onSubmitted` callback. Previews обновлены (homeVM extracted в `let`).
- `Shared/Resources/Localizable.xcstrings` — 24 новых ключа.

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **`. ReadLints — clean. Полный suite зелёный (29 новых тестов).

**Известные debt'ы:**

- `c98-rolling-counter-not-cross-event` — counter rolls _within_ a single toast (N-1 → N). При двух back-to-back saves каждый toast — fresh `.id`-rebuild, между ними нет rolling transition'а (cup #137 → cup #138 = два независимых toast'а, не один с roll'ом). Apple-correct поведение для discrete events; если позже захочется continuous count tile на Home — там и применим тот же `.contentTransition`.
- `c98-month-keyed-expensive` — `.expensive` милестоун fires максимум 1× в календарный месяц (stableID = `expensive:YYYY-MM`). Power-user, который пьёт expensive coffee ежедневно весь месяц, увидит только первый. Принято осознанно — "не надоест" overrides "every outlier counted".
- `c98-once-ever-streak-country-place` — streak/country/place/currency stableID'ы НЕ session-stamped, а ordinal-only. Юзер, broken-streak'аем restored до 7 days, не получит повторный "On a Streak" overlay. Trade-off в пользу не-надоест-семантики.

**Открытые решения:** none new.

**Manual smoke checklist (передаю user'у):**

1. **Toast — fresh save без milestone'а.** Drink/size/price + place → bottom toast, counter тиккает N-1 → N, light haptic.
2. **firstCup — wipe install + sign-up + 1st ever save.** Top-anchored gradient overlay, "FIRST SIP" + "Welcome to your coffee journey.", auto-dismiss ~3s.
3. **cupTotal[10]** — prefill 9 records + add 10th → "MILESTONE" overlay с "10 cups and counting.".
4. **streak[7]** — prefill 6 consecutive days + add today → "ON A STREAK" + flame icon.
5. **countryNew[1]** — first-ever save в новой стране с countryCode (любое distinct location'е) → "EXPLORER" + globe.
6. **achievement collision** — 5-й distinct drink + 3-й country fires `experimenter` achievement (C85). Save-toast НЕ должен показываться (suppress'ится через `achievementUnlockPending: true`); видим только UnlockCelebrationView.
7. **Reduce Motion** — Settings > Accessibility > Motion ON → toast без spring, milestone без sparkle drift / scale entrance, only opacity. Counter `.contentTransition` падает в `.identity`.
8. **Multi-save burst** — 3 saves подряд за 5s → 3 toast'а, counter правильно идёт N → N+1 → N+2 → N+3, никаких overlap'ов (новый event `.id`-rebuilds view).
9. **Rotation** — 8 saves подряд → 8 разных copy variants, 9-й save = вариант #1.
10. **VoiceOver** — trigger toast / milestone, проверить произношение ("Cup 137 saved", "Tap to dismiss").

**Closes C98 post-save celebration system. Next: C99 (TBD per phase-plan, либо смена фазы).**

---

**Previous update:** 2026-06-01 — closed **C97.3** AddRecord wizard polish round 3 (post-C97.2 manual smoke). 5-point review: refinement of C97.2's section spacing + pulse animation rewrite (round-trip bug fix) + Step 2 map preview overhaul (full-width, doubled height, contrast bump on address overlay). Все правки — presentational; ViewModel / Domain не тронуты.

**Что поменялось:**

1. **Section spacing refined: `.listSectionSpacing(20)` → `.listSectionSpacing(.compact)`** на Step 1 + Step 3 (Step 2 по-прежнему нетронут). Первая попытка C97.2 — кастомное `(20)` — дала visually-неотличимый result (clamp'илось снизу или iOS интерпретировал как `.default`); Apple-canonical preset `.compact` (~10-12pt) дал заметное уменьшение зазоров под раскрытыми wheel'ями.

2. **Pulse animation rewrite: `@State + .repeatForever(value:)` → `TimelineView(.animation)`.** Предыдущий C97.2 pattern имел round-trip баг — `currentRingPulse @State` устанавливался в `true` один раз на `.onAppear`, на возвращении на Step 1 после Step 1 → Step 2 → Step 1 значение уже было `true`, SwiftUI не видел изменения, анимация замирала. `TimelineView` clock-driven (sin(t·2π/1.2), ~60fps) не зависит от lifecycle, всегда консистентен. Стоимость — один 38pt circle, negligible. Удалён `@State currentRingPulse` + `.onAppear`/`.onChange` choreography из `currentRing(pulsing:)`. Параметры pulse'а сохранены: scale 1.0 ↔ 1.12 + opacity 0.55 ↔ 0.25, gated на `isCurrent && !complete && !reduceMotion`.

3. **Step 2 map preview: full-width edge-to-edge.** До C97.3 row'а имела стандартный `Form` chevron `>` справа (~24pt) + internal padding (~16pt с каждой стороны):
    - **Chevron removed** через `ZStack`-trick: invisible `NavigationLink { dest } label: { EmptyView() }.opacity(0)` под `AddRecordMapPreview` с `.allowsHitTesting(false)`. Tap'ы проходят сквозь preview на link, который пушит `LocationDetailMapView`. **Почему не `Button + .navigationDestination(isPresented:)`** — пробовал первым подходом, но `.navigationDestination` на TabView(.page) chain не fire'ит reliably (TabView page-style создаёт собственный navigation context, swallow'ит destination'ы). ZStack-trick — Apple-blessed pattern для card-rows без chevron (Settings "Account Settings", Find My location cards).
    - **Row insets removed** через `.listRowInsets(EdgeInsets())` — карта заполняет section's pill width edge-to-edge. Map уже имеет `RoundedRectangle(cornerRadius: 14)` clipShape, визуально читается как self-contained card.

4. **Map height — 160 → 320pt** (`AddRecordMapPreview.body`). Step 2 имел ~280pt пустого пространства под preview'ой до bottom indicator'а; doubling canvas'а turns map into hero element страницы (Apple Find My / Maps idiom — map *is* the content, не thumbnail). Pin glyph 30pt с `.offset(y: -16)` остался по центру canvas'а.

5. **Address overlay contrast bump** (`addressCapsule`). Жалоба: «Avenue Victoria, 75004 Paris, France» терялась на цветной карте Парижа. Что изменилось:
    - `.ultraThinMaterial` → `.regularMaterial` (плотнее scrim, лучше отделяет capsule от map background).
    - Address text `textSecondary` → `textPrimary` + `font.weight(.medium)` — теперь name (footnote.semibold) + address (caption1.medium) одного visual weight'а.
    - Apple Maps "Suggested Places" cards над satellite view используют ту же связку.

**Файлы:**
- `Features/AddRecord/Presentation/AddRecordView.swift` — `.listSectionSpacing(.compact)` (вместо `(20)`) на двух Form'ах; `currentRing(pulsing:)` rewrite через `TimelineView(.animation)` (удалён `@State currentRingPulse`); `placeSection` rewrite через ZStack-trick (invisible NavigationLink + `.allowsHitTesting(false)` map preview) + `.listRowInsets(EdgeInsets())`. Doc-comment'ы обновлены.
- `Features/AddRecord/Presentation/AddRecordMapPreview.swift` — `frame(height: 320)` (было 160); `addressCapsule` повышен contrast (`.regularMaterial` + `textPrimary` + `.medium` weight). Doc-comment обновлён.

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **`. Никаких новых unit-тестов — все правки чисто visual. Полный suite зелёный.

**Известные debt'ы:** none new. Открытые с C97.1 (`addrecord-wizard-continue-key-sirota`, `addrecord-wizard-no-snapshot-tests`) — без изменений.

**Открытые решения:** none new.

**Manual smoke (выполнен — все 5 точек подтверждены user'ом):**

1. Step 1 + Step 3 при раскрытых wheel'ях помещаются без forced-scroll'а; Step 2 spacing нетронут.
2. Pulse на incomplete current step alive, после round-trip Step 1 → Step 2 → Step 1 не залип, корректно останавливается на complete state.
3. Map preview на Step 2 — full-width 320pt без chevron, tap pushes на detail map.
4. Address capsule «Avenue Victoria, 75004 Paris, France» читается чётко на цветной карте.
5. Reduce Motion: ring static при ON, layout не прыгает при toggle.

**Closes C97.3 polish round 3. Next: C98 (post-save celebration system).**

---

**Previous update:** 2026-06-01 — closed **C97.2** AddRecord wizard micro-polish (3 точечных правки на C97.1: section spacing на Step 1+3, симметричный numbered-only indicator, pulsing ring на current incomplete step). Закрывает manual-smoke feedback на C97.1 без architectural изменений.

**Что поменялось:**

1. **Section spacing — `.listSectionSpacing(20)` на Step 1 и Step 3** (Step 2 не тронут). Дефолт `Form` insetGrouped = ~34pt между секциями; 20pt = промежуточный half-step (не агрессивный `.compact` ~12pt). Цель: при раскрытом inline wheel'е (drink/size на Step 1, place-type на Step 3) форма помещается без forced-scroll'а. Step 2 имеет всего 2 секции (date + map preview) и достаточно воздуха — не сжимаем. **Уточнено в C97.3:** `(20)` оказалось visually-неотличимым от дефолта; в C97.3 заменено на `.compact`.

2. **Indicator — number ВСЕГДА, без checkmark'а.** Pre-C97.2 ветка `if isComplete { Image("checkmark") } else { Text(number) }` приводила к асимметричному `[1 — ✓ — ✓]` на свежей форме (smart-defaults C95 + auto-detect C96 пред-completed Steps 2 & 3, Step 1 с пустым price'ом — единственный incomplete). User-feedback: "где 2 и 3?". Apple Wallet "Add Card" onboarding idiom — number unconditionally, state через color/fill:
    - Complete: filled `brandPrimary` + `textOnBrand` number.
    - Incomplete: clear fill + `textTertiary.opacity(0.6)` outline + `brandPrimary` number.
    - Current: концентрический ring поверх (см. #3).

3. **Pulsing ring на current step** — `.repeatForever(autoreverses: true)` 1.2s ease-in-out, scale 1.0 ↔ 1.12 + opacity 0.55 ↔ 0.25. **Round-trip баг обнаружен в smoke; в C97.3 переписано через `TimelineView(.animation)`** (см. C97.3 entry).

**Файлы:**
- `Features/AddRecord/Presentation/AddRecordView.swift` — `.listSectionSpacing(20)` на двух Form'ах + `currentRingPulse` state + `reduceMotion` env + новый `currentRing(pulsing:)` helper + `badge(for:)` упрощён (one branch для number, всегда). Doc-comment в шапке `stepIndicator` обновлён под C97.2 idiom.

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **`. Никаких новых unit-тестов — все правки чисто visual. Полный suite зелёный.

**Closes C97.2 micro-polish.**

---

**Previous update:** 2026-06-01 — closed **C97.1** AddRecord wizard polish pass. Прошёлся 12-пунктовым review'ом по только что закрытому C97: переписал navigation на free-swipe + toolbar buttons, передвинул step indicator вниз с numbered checkmark badges, отцентровал hero block, проредил chevron'ы, привёл place-type к inline wheel pattern (как drink/size), переименовал section headers в тематические question'ы и сменил hero copy на present-tense / cosy. AddRecord теперь читается как Apple-native form-builder вместо чек-листа.

**Что поменялось:**

1. **Free-navigation wizard.** `TabView(.page, indexDisplayMode: .never)` вместо `switch step` + `.transition` cross-fade'а. Юзер теперь свободно свайпает Step 1↔2↔3 в любом направлении, тот же gesture wired'ится через toolbar:
    - **Step 1:** `Cancel` (top-leading, dismiss form) | `Next` (top-trailing, всегда enabled).
    - **Step 2:** `Back` (prev step) | `Next` (всегда enabled).
    - **Step 3:** `Back` (prev step) | `Add` (gated на `viewModel.canSubmit`).
    Sticky bottom CTA pill полностью **удалён** — все navigation control'ы теперь в standard nav-bar'е (Apple Wallet / Health / Mail composer idiom). Tap'ы на disabled `Add` (Step 3 + invalid draft) теперь **auto-jump'ают на первый incomplete step** + flip'ают `didAttemptSubmit = true` чтобы surface'ить missing-fields hint.

2. **Bottom step indicator — numbered badges + connector line.** Вместо 3 точек размером 7-9pt теперь 3 28pt circle-badges соединённые 2pt линией:
    - Complete (mandatory satisfied): filled `brandPrimary` + `checkmark` glyph.
    - Incomplete: outline `textTertiary.opacity(0.6)` + step number `1`/`2`/`3`.
    - Current: extra concentric ring (`brandPrimary.opacity(0.5)` 38pt) поверх любого base state'а — юзер всегда видит «где я» независимо от прогресса.
    - Connector line: filled `brandPrimary` если оба соседних step'а complete, иначе faded `textTertiary.opacity(0.35)`.
    - **Все badge'и tappable** (free-navigation jump). VoiceOver сохранил `addRecord.wizard.indicator.a11y` контракт.
    - Sit'ит в `safeAreaInset(edge: .bottom)` поверх `.regularMaterial` background'а — не скроллится с form'ой, всегда виден.

3. **Missing-fields hint** под индикатором — appearance после первого tap'а на disabled `Add`. Текст указывает первый incomplete step (`addRecord.wizard.missing.step1/2/3`) — юзер уже auto-jumped'ом туда отправлен, hint поясняет почему. Не нагает на чистом open'е (`didAttemptSubmit` стартует `false`), включается только после explicit submit attempt'а — Apple Settings «Apple ID Verification Required» idiom (тёплая amber-warning копия, не угрожающая).

4. **Hero — centered VStack** (icon + headline + subtitle) вместо leading-aligned HStack. 56pt brand-tinted disc + 26pt SF Symbol сверху, ниже title3.semibold question-style headline (centered, multilineTextAlignment), ниже footnote secondary subtitle. Apple Wallet «Add Card» onboarding idiom — hero stand'ит как «эмоциональный akcent» страницы, отдельно от functional form-rows.

5. **Hero icons swapped** чтобы не пересекаться с section header glyph'ами:
    - Step 1: `cup.and.saucer.fill` → **`cup.and.heat.waves.fill`** (steaming cup — тематичнее, не дублирует section icons drink/size/price).
    - Step 2: `mappin.and.ellipse` → **`clock.fill`** (place section уже использует `mappin.and.ellipse`).
    - Step 3: `sparkles` (kept — не пересекается со star.fill / tag.fill / text.bubble.fill).

6. **Hero copy — present-tense + cosy:**
    - Step 1: «What did you have?» → **«What's in your cup?»** / «Что вы пили?» → «Что в вашей чашке?» (логировать момент **во время** sipping'а теперь грамматически работает).
    - Step 1 sub: «Tell us about your coffee.» → **«Drink, size, price.»** / «Расскажите о напитке.» → «Напиток, размер, цена.» (tiny inventory of the page — сразу видно что заполнить, без воды).
    - Step 2 sub: «When and where you had it.» → **«When and where.»** / «Когда и где это было.» → «Когда и где.» (matched сжатый стиль Step 1 sub).
    - Step 2 / Step 3 headlines + Step 3 sub kept (already cosy).

7. **Section headers — thematic question-style.** Каждый section теперь имеет свою маленькую тему (вместо verbatim-row-label):
    - drink: «What drink?» → **«Your brew»** / «Ваш кофе».
    - size: «What size?» → **«How big?»** / «Какого размера?».
    - price: «How much?» (kept — уже подходит).
    - date: «When?» (kept).
    - place: «What place?» → **«Where?»** / «Где?».
    - rating: «Rating» → **«Worth it?»** / «Понравился?».
    - notes: «Notes» → **«Coffee thoughts»** / «Мысли о кофе».
    - placeType: «Place type» → **«The setting»** / «Обстановка».
    Row labels (`Drink: Espresso`, `Size: Small`) **сохранены** — Apple Settings/Health row idiom пары label+value читается естественнее чем value-only (исходное предложение dropнуть row label было отвергнуто). С тематическими headers не остаётся ощущения дубликата (`Your brew → Drink: Espresso` читается как «contextual tag → key:value»).

8. **PlaceType конвертирован в inline wheel** (mirror drinkSection / sizeSection):
    - Row clicks → expand'ит wheel под собой (с custom places поверх system'ных, emoji-prefix у custom).
    - «Manage all places» footer push'ит full picker для long-tail edits (add custom + paywall + delete).
    - Заменил `placeTypeOverrideSection` (NavigationLink push) на `placeTypeSection` (`inlinePickerRow` + `placeTypeWheel` + `managePushRow`).
    - Step 3 reorder: **photos → rating → place-type → notes** (placeType ↔ notes swap'нуты — placeType ближе к photo/rating logical group'ы, notes теперь самый последний с самой большой потенциальной keyboard-occluded-area).

9. **Chevron declutter.** Удалены `>` glyph'ы со всех row'ов где tap'er обвиоусли drill'ает down:
    - drinkType / drinkSize / placeType inline picker rows — не было `chevron.right`, но был `chevron.up/down` для expansion state'а; сейчас чисто текст без icon'а (Apple Calendar «Repeat Every» row тоже without expand-arrow).
    - price row → numpad sheet (kept tappability via background highlight, no chevron).
    - placeType override row → теперь wheel inline, no chevron.
    - Map preview wrapper'а — `mappin.circle.fill` icon с address capsule также убран (см. #11).

10. **Numpad currency chip — code only.** Убран `currency.symbol` из chip'а: «$ USD ›» / «RUB RUB ›» (RUB совпадает по symbol/code — выглядело как баг) → теперь просто «USD ›» / «RUB ›». Symbol всё ещё показан в amount display'е двумя строками ниже — duplication устранена. Chip — `subheadline.weight(.semibold)` в brand-amber, остался pillshape.

11. **Address capsule — без leading icon** (full-bleed capsule поверх карты). `mappin.circle.fill` glyph удалён из `AddRecordMapPreview.addressCapsule(for:)` — он дублировал section header'ный `mappin.and.ellipse` icon, плюс центрированный pin glyph на самой карте уже telegraph'ит «это map row». Capsule теперь чистый text stack (name semibold + address caption1).

**Архитектура — что осталось:**

- `WizardStep` enum (3 case'а, raw Int'ы) + `InlinePicker` enum (теперь 3 case'а с `.placeType`) — по-прежнему private SwiftUI state.
- `AddRecordViewModel` — **не тронут** в C97.1. Validation contract (`invalidFields` / `canSubmit`) wizard переиспользует через новый helper `isStepMandatoryComplete(_:)` (filter по relevant `Field`-keys per step).
- Auto-detect (C96) сохраняет outer `.task` parallel'ность с `start()`.
- Numpad sheet `.medium`/`.large` detents (C96) сохранены.

**+8 новых l10n keys:**
- `addRecord.action.next` ("Next" / "Далее").
- `addRecord.action.back` ("Back" / "Назад").
- `addRecord.placeType.manage` ("Manage all places" / "Все места") — footer под inline place-type wheel.
- `addRecord.wizard.missing.step1` ("Step 1 still needs your drink, size and price." / "На шаге 1 не хватает напитка, размера или цены.").
- `addRecord.wizard.missing.step2` ("Step 2 still needs the date and place." / "На шаге 2 не хватает даты или места.").
- `addRecord.wizard.missing.step3` ("Step 3 still needs the place type." / "На шаге 3 не выбран тип места.").

**8 keys изменили value** (prev → new):
- `addRecord.section.drink` ("What drink?" → "Your brew" / "Ваш кофе").
- `addRecord.section.size` ("What size?" → "How big?" / "Какого размера?").
- `addRecord.section.place` ("What place?" → "Where?" / "Где?").
- `addRecord.section.rating` ("Rating" → "Worth it?" / "Понравился?").
- `addRecord.section.notes` ("Notes" → "Coffee thoughts" / "Мысли о кофе").
- `addRecord.section.placeType` ("Place type" → "The setting" / "Обстановка").
- `addRecord.wizard.step1.headline` ("What did you have?" → "What's in your cup?" / "Что в вашей чашке?").
- `addRecord.wizard.step1.sub` ("Tell us about your coffee." → "Drink, size, price." / "Напиток, размер, цена.").
- `addRecord.wizard.step2.sub` ("When and where you had it." → "When and where." / "Когда и где.").

`addRecord.wizard.continue` оставлен в catalog'е — sirota после C97.1 (toolbar Next/Add заменили sticky CTA), но xcstrings tolerate'ит unused keys; почистим в Phase 9 release prep'е если ещё пригодится для другого CTA.

**Файлы:**
- `Features/AddRecord/Presentation/AddRecordView.swift` — full rewrite (~640 LoC). `TabView(.page)` + `wizardToolbar` + `bottomBar` (indicator + missing-fields hint) + `stepHero(for:)` centered + `placeTypeSection` inline wheel + Step 3 reorder + chevron strip. Doc-comment в шапке файла раскрывает C97.1 polish в деталях.
- `Features/AddRecord/Presentation/AddRecordPriceInputSheet.swift` — `currencyChip` simplified до code-only (symbol удалён).
- `Features/AddRecord/Presentation/AddRecordMapPreview.swift` — `addressCapsule(for:)` без leading icon'а.
- `Shared/Resources/Localizable.xcstrings` — +6 new keys, 9 keys изменили value.

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST EXECUTE SUCCEEDED **`. Никаких новых unit-тестов — все изменения чисто presentational (View-layer SwiftUI state). Validation gates переиспользуют `viewModel.invalidFields` / `viewModel.canSubmit` который уже покрыт `AddRecordDraftTests` (~30 тестов) + `AddRecordViewModelTests`. Все existing test-suite'ы зелёные (включая `AddRecordSmartDefaultsTests`, `AddRecordPOIPlaceTypeMapperTests`, `AddRecordViewModelAutoDetectTests` с C95/C96).

**Известные debt'ы (новые в C97.1):**
- `addrecord-wizard-continue-key-sirota` — `addRecord.wizard.continue` больше не используется (toolbar Next/Add заменили sticky CTA). Не удаляем сейчас на случай возврата к bottom-CTA в Phase 9 polish'е; если в release prep решим что навсегда toolbar-only — почистим.
- `addrecord-wizard-no-snapshot-tests` — оставлен с C97. TabView(.page) layout / centered hero / numbered badge indicator визуально не покрыты ни snapshot'ами, ни UI-тестами. Polish-кандидат для Phase 9.

**Открытые решения** — нет новых, прежние из C97 закрыты:
- ~~«Make it yours» 4-в-1 vs split на 3a/3b~~ — manual smoke C97 подтвердил что 4 sections читаются ОК; в C97.1 reorder ушёл photo→rating→placeType→notes, ничего не split'илось.
- ~~«Add coffee» CTA chevron на Step 3?~~ — moot после C97.1, CTA вообще нет в bottom'е, есть `Add` button в top-trailing toolbar'е (стандартный idiom).

**Manual smoke checkpoint:**

1. **Free-swipe navigation:** Open AddRecord. На Step 1 — swipe ←→ свободно. После переключения hero, form, headlines меняются. **Expected:** swipe gesture работает плавно, форма не дёргается, scroll внутри Form vertical-only (не конфликтит с TabView horizontal swipe).
2. **Toolbar buttons:** Step 1 — `Cancel` (leading) + `Next` (trailing). Step 2 — `Back` + `Next`. Step 3 — `Back` + `Add`. **Expected:** Tap'ы на Next/Back плавно сдвигают page'у с native page-swipe animation'ом.
3. **Bottom indicator:** на Step 1 — first badge ringed (current), 1/2/3 numbered (или checkmark если smart-default'ы заполнили mandatory). Connector line filled brand если соседние complete, иначе faded. Tap badge 2 → jump на Step 2 (current ring перепрыгивает). Tap badge 1 → back.
4. **Submit attempt with invalid draft:** Open AddRecord (фресш юзер без history → drink/size empty). Swipe до Step 3 → tap `Add`. **Expected:** auto-jump на Step 1, badge 1 ringed (current), missing hint *«Step 1 still needs your drink, size and price.»* появляется под индикатором amber-warning текстом.
5. **Hero centering:** на каждом step'е icon + headline + subtitle центрированы по horizontal axis. Section headers (Your brew / How big? / etc.) — by-default left-aligned (`Form` Section header behavior).
6. **Section copy:** Step 1 — «Your brew» / «How big?» / «How much?». Step 2 — «When?» / «Where?». Step 3 — «Worth it?» / «The setting» / «Coffee thoughts» (placeType перед notes). Под каждым thematic header — verbatim row label («Drink: Espresso» / «Size: Small» / «Amount: 3.50 USD» / «Date: Today» / etc.).
7. **PlaceType inline wheel:** на Step 3 tap «Place type» row → wheel разворачивается под row'ом (custom places сверху с emoji-prefix, system bundled ниже). «Manage all places» footer → push full picker.
8. **Numpad currency chip:** Step 1 → tap price tile → numpad sheet. Currency chip teper'ь только code (например, «USD ›» / «RUB ›») без duplicate'ного $/₽ glyph'а. Symbol всё ещё в amount display'е двумя строками ниже.
9. **Map address capsule:** Step 2 → wait auto-detect → address capsule поверх карты должна быть без leading mappin icon (только text stack — name semibold + address caption1). Pin glyph центрированный на карте остаётся.
10. **Localization sanity:** Settings → Language → Russian. Все hero copy + section headers + toolbar buttons + missing hints → на RU. Length sanity: «Какого размера?» (longest section header в RU) умещается без overflow'а на iPhone SE.

**Closes Phase 8.5 polish pass C97.1. Next: C98 (post-save celebration system, либо если что-то всплывёт в smoke'е C97.1 — мини-polish-step C97.2).**

---

**Previous update:** 2026-06-01 — closed **C97** Phase 8.5 AddRecord part 3 (3-step wizard W3-A: «What did you have?» / «Pin the moment» / «Make it yours»). Финальная часть AddRecord-overhaul'а (C95 ✅ → C96 ✅ → C97 ✅). Single Form'а от C95/C96 заменена на тематическую цепочку из трёх коротких страниц с question-style headlines — форма теперь читается как маленький разговор, а не налоговая декларация.

**Архитектура wizard'а:**

- **`WizardStep` enum** (`.what` / `.pin` / `.make`) живёт в `AddRecordView` как private state. `Int` raw value двойного назначения — индекс точки на page-indicator'е и порядок навигации.
- **State source-of-truth остался в `AddRecordViewModel.draft`.** Wizard — это purely presentational concern: текущий step + `expandedInlinePicker` (resets on transition) + `isPriceSheetPresented` живут в `@State` View'а. Ходить туда-сюда между шагами не теряет user input — все поля draft'а живут одной непрерывной структурой.
- **Layout per step** (sticky bottom CTA + scrollable middle):
  ```
  NavigationStack
    VStack(spacing: 0)
      stepIndicator      // 3 dots, ~24pt
      stepHero           // 44pt icon-disc + headline + subtitle, ~88pt
      stepFormContainer  // takes available height; cross-fades on .id(step)
      Spacer
      ctaBar             // sticky bottom on .regularMaterial
  ```
- **Step transitions:** `withAnimation(.snappy(duration: 0.25))` + `.transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))` — wizard slides "вперёд по чтению" при advance, "назад" при tap на пройденную точку. `.id(step)` принуждает SwiftUI пересоздать subtree чтобы `.transition` сработал.
- **Auto-detect (C96) остался на outer `.task`** — стартует параллельно с `start()` сразу при появлении View'а, не дожидается момента когда юзер дойдёт до Step 2. К тому времени как юзер тапает Continue с первого шага, place чаще всего уже filled — Continue button мгновенно переходит из disabled в enabled state без waiting'а на radio fix.

**Step indicator (3 dots, Apple PageControl idiom):**

- Active dot — `brandPrimary` 9×9pt (slightly bigger чем passed/future).
- Past dots — `brandPrimary.opacity(0.35)` 7×7pt + tappable (back-navigation).
- Future dots — `textTertiary.opacity(0.4)` 7×7pt + non-tappable (forward jumps requires passing each step's gate).
- VoiceOver: `addRecord.wizard.indicator.a11y %lld %lld` — "Step 1 of 3" / "Шаг 1 из 3" на whole-row level (individual dots `accessibilityHidden`).

**Step hero (rounded card):**

- 44pt brand-tinted disc слева (`Color.app.brandPrimary.opacity(0.14)` fill + 20pt SF Symbol в `brandPrimary`) + VStack(headline=title3.semibold, subtitle=footnote textSecondary) — Apple Wallet "Add Card" onboarding visual idiom.
- Icons: `cup.and.saucer.fill` (Step 1) / `mappin.and.ellipse` (Step 2) / `sparkles` (Step 3 — signals "the magic touches").
- Cross-fades on step transitions (`.id(step)` + `.transition(.opacity.combined(with: .move(edge: .top)))`).

**CTA bar (sticky bottom, brand-amber pill 50pt):**

- Step 1 / Step 2: «Continue ›» — chevron-right glyph appended.
- Step 3: «Add coffee» (existing `addRecord.action.add` key) — без chevron'а, signals terminal action.
- Disabled state: `brandPrimary.opacity(0.35)` fill + 0.85 opacity на text.
- Background `.regularMaterial` чтобы scrollable form'а под ним приятно затухала на edge'е (Apple Notes / Settings idiom).

**Per-step CTA gating** (`isCurrentStepCTAEnabled`):

- Step 1 (`.what`): `invalidFields.intersection([.drinkType, .drinkSize, .priceAmount, .currency]).isEmpty`.
- Step 2 (`.pin`): `invalidFields.intersection([.date, .place]).isEmpty` — auto-detect обычно уже filled place'ом, так что button моментально enabled на appear.
- Step 3 (`.make`): `viewModel.canSubmit` — full draft validation (covers anything user мог invalidate'ить stepping back). PlaceType мандатный для draft.isValid()? Не проверял — посмотрю в `AddRecordDraft.invalidFields`. Если placeType мандатный → user'а с auto-detected'ом `"other"` value'ы ничего не блокирует; если фейлит auto-detect и placeTypeID остаётся nil → Step 3 CTA блокирован пока юзер не выберет тип через override row. Защита от ошибки при submit'е.

**Что в каком step'е:**

- **Step 1 «What did you have?»** — drink (inline wheel, C95) + size (inline wheel, C95) + price (numpad medium sheet, C96).
- **Step 2 «Pin the moment»** — date picker + map preview (с auto-detected address overlay из C96 / тапаем для detail map).
- **Step 3 «Make it yours»** — photos (`AddRecordPhotosSection`, существующая) + rating (`AddRecordRatingPicker`, существующая) + notes (textfield + counter) + place-type override (`AddRecordPlaceTypePicker` push, новая section). Иконки sections: `star.fill` / `text.bubble.fill` / `tag.fill`.
- **placeType override row восстановлен** (was removed в C95). Tap → push на существующий `AddRecordPlaceTypePicker`. Auto-detected category (e.g. `"cafe"` from snapped POI) показан как current value справа; user'у редко нужно менять, но картинка типа "office" / "park" / "home" доступна для long-tail случаев которые MapKit POI category не покрывает.

**Удалено из `AddRecordView`:**

- `addCTAPill` (toolbar trailing) → перешёл в bottom `ctaPill` с per-step label switching.
- `optionalSection` DisclosureGroup → распался на 3 отдельные section'ы Step 3 (`ratingSection` / `notesSection` / `placeTypeOverrideSection`).
- L10n key `addRecord.section.optional` (sirota — никто больше не использует).

**+10 новых l10n keys** (5 EN + 5 RU pairs):

- `addRecord.section.notes` ("Notes" / "Заметки").
- `addRecord.section.placeType` ("Place type" / "Тип места").
- `addRecord.section.rating` ("Rating" / "Оценка").
- `addRecord.wizard.continue` ("Continue" / "Далее").
- `addRecord.wizard.indicator.a11y %lld %lld` ("Step %1$lld of %2$lld" / "Шаг %1$lld из %2$lld").
- `addRecord.wizard.step1.headline` ("What did you have?" / "Что вы пили?").
- `addRecord.wizard.step1.sub` ("Tell us about your coffee." / "Расскажите о напитке.").
- `addRecord.wizard.step2.headline` ("Pin the moment" / "Зафиксируйте момент").
- `addRecord.wizard.step2.sub` ("When and where you had it." / "Когда и где это было.").
- `addRecord.wizard.step3.headline` ("Make it yours" / "Сделайте запись своей").
- `addRecord.wizard.step3.sub` ("Optional details. Skip if you like." / "По желанию. Можно пропустить.").

**-1 sirota key** (`addRecord.section.optional`).

**Файлы:**

- `Features/AddRecord/Presentation/AddRecordView.swift` — full rewrite (~570 LoC). `WizardStep` enum + step transitions + per-step bodies + CTA bar + cross-fade transition wrapper. Doc-comment в шапке файла раскрывает 3-step contract + Apple precedents.
- `Shared/Resources/Localizable.xcstrings` — +10 new keys, -1 sirota.

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **`. Никаких новых unit-тестов — wizard step transitions / layout / CTA gating живут полностью в View-layer (`@State` SwiftUI), purely presentational. Гейтинг binding'и (`isCurrentStepCTAEnabled`) построены поверх `viewModel.invalidFields` / `viewModel.canSubmit` — оба уже покрыты `AddRecordDraftTests` (~30 тестов) + `AddRecordViewModelTests`. Manual smoke — единственно осмысленный tool для wizard'а; шаги для проверки описаны ниже.

**Известные debt'ы (новые в C97):**

- `addrecord-wizard-no-snapshot-tests` — 3-step layout / hero / page-indicator визуально не покрыты ни snapshot'ами, ни UI-тестами. Apple-native `.transition` + `.id`-based cross-fade redo'ятся без regression risks (no custom animation curves, no shared element transitions). Polish-кандидат если в Phase 9 release prep решим инвестировать в snapshot suite.

**Открытые решения (новое):**

- **«Make it yours» все 4 поля скриптеть в одну page'у vs split на 3a/3b** — 4 sections (photos / rating / notes / placeType) на одной странице может казаться перегружено если пользователь развёрнет note editor (3-6 lines × `.font(.app.body)` ≈ 70-130pt + counter). На iPhone SE будет тесно; на 17/Pro нормально. **Решение C97**: оставить 4-в-1, потому что Step 3 опциональный — даже если scroll нужен, на 99% case'ов юзер либо пропустит, либо потрогает 1-2 поля. Если manual smoke на iPhone SE покажет cramped layout — переоткрываем как C97.1 polish с split'ом 3a (photos+rating, "Capture") / 3b (notes+placeType, "Refine"), но тогда суммарно 4 шага — идёт в trade-off с "не хочется больше 3х шагов".
- **«Add coffee» CTA чувствуется terminal без chevron'а?** — я убрал chevron на Step 3 чтобы visual'но различить advance vs submit. Apple Wallet "Add Card" terminal page тоже без chevron'а ("Add" — single label). Если smoke покажет confusion («куда я попаду?») → можно swap на checkmark или icon-less.

**Manual smoke checkpoint:**

1. **Step 1 happy path:** Open AddRecord (Home `+`). **Expected:**
    - 3 dots indicator вверху (1-я подсвечена, 2 и 3 серые).
    - Hero «What did you have?» / «Tell us about your coffee.» с cup-and-saucer glyph'ом.
    - Form: drink wheel (inline picker) + size wheel + price tile.
    - Bottom — disabled brand-amber «Continue ›» pill.
    - Tap drink → wheel раскрывается. Pick «Espresso» → row collapse'ится, value справа. Same для size («Small»). Tap price → numpad sheet medium → type «3.50» → Done.
    - Continue pill — теперь enabled (drink + size + price + currency валидны).
    - Tap Continue → wizard slide left, Step 2 прилетает с trailing.
2. **Step 2 happy path:** **Expected:**
    - Indicator: dot 1 dim brand, dot 2 large brand, dot 3 grey.
    - Hero «Pin the moment» / «When and where you had it.» с mappin glyph'ом.
    - Date picker (inline) — defaulted today.
    - Map preview — если auto-detect успел, address-капсула наверху карты; если ещё в процессе — «Locating you…» spinner; если permission denied — пустая карта.
    - Continue enabled когда place != nil + date в диапазоне.
3. **Step 3 happy path:** **Expected:**
    - Indicator: 1 dim, 2 dim, 3 large brand.
    - Hero «Make it yours» / «Optional details. Skip if you like.» с sparkles glyph'ом.
    - 4 sections: Photos (+ icon, n/N counter), Rating (5 stars, untapped grey), Notes (multiline editor, 0/1000 counter), Place type (current = «Cafe» / «Other» из auto-detect; tap → picker).
    - CTA pill — «Add coffee» (без chevron'а). Enabled.
    - Tap Add → submit, dismiss.
4. **Back-navigation:** На Step 2 — tap dot 1 → wizard slide right back to Step 1. Все поля сохранились. Tap «Continue» (всё ещё enabled) → быстро вернулись на Step 2. Тоже Step 3 → tap dot 2 → возврат на Step 2.
5. **Forward-jump запрещён:** На Step 1 tap на dot 2 / dot 3 — не должно реагировать (button disabled через `isPast` guard).
6. **Cross-step state preservation:** Step 1 → tap drink → выбери «Cappuccino» → раскрой size wheel → Continue → Step 2 → wait auto-detect → Continue → Step 3 → впиши note «утро» → tap dot 1 → Step 1. **Expected:** drink = Cappuccino, size selected, price intact. Note ещё в draft (Step 3 покажет если вернуться). Wheel — автоматически collapsed (transition reset'ит `expandedInlinePicker`).
7. **Cancel × всегда виден:** на любом шаге → tap Cancel в top-leading → form dismisses. Draft теряется (по дизайну — нет drafts/persistance pre-submit).
8. **Russian Dynamic Type:** Settings → Accessibility → Larger Text → max → wizard headline в hero должен корректно усажваться (`minimumScaleFactor(0.7)`). Page indicator dot'ы и CTA pill — без overflow'а.

**Closes Phase 8.5 AddRecord overhaul part 3 of 3 (revised C97). AddRecord chain (C95 → C96 → C97) полностью закрыт. Next: C98 (post-save celebration system).**

---

**Previous update:** 2026-06-01 — closed **C96** Phase 8.5 AddRecord part 2 (auto-detect on appear + reverse-geocoded address overlay + POI-derived placeTypeID + numpad medium detent). Часть 2 из 3 AddRecord-overhaul'а (C95 ✅ → C96 ✅ → C97 pending).

**Что поменялось:**

1. **Auto-detect place on appear.** Новый `AddRecordViewModel.autoDetectInitialPlaceIfNeeded()` стартует параллельно с `start()` из `AddRecordView.task`. Three-step pipeline:
    - `currentLocationProvider.currentCoordinates()` — one-shot `CLLocationManager.requestLocation()` под капотом.
    - `geocodingService.reverseGeocode(...)` — turns coordinates into a human-readable address.
    - `nearbyPOIService.search(...)` over a 30m bounding box — если POI within snap radius, его `name` + `category` override the geocoded title.
    - **Silent on every failure** (permission denied, offline, geocoder noResults, POI rate-limit) — Map preview просто остаётся пустым, юзер вручную выбирает тапом. Никакой error-banner'ы (auto-detect — сервис, не контракт).
    - **Skipped if caller pre-set `draft.place`** — Calendar's per-day flow и GeoMap's pin-prefill carry an authoritative place which must not be overridden.
    - **One-shot per VM session** через `hasAutoDetectAttempted` guard — manual clear → re-task ≠ повторное auto-detect (юзер очистил намеренно).
    - **Race-safe**: дефенсивный `guard draft.place == nil else { return }` после await'а POI search'а — если юзер успел тапнуть карту и выбрать manually пока радио fire'ило up GPS, его выбор не клобберится.

2. **POI category → placeTypeID mapping.** Новый pure-core `AddRecordPOIPlaceTypeMapper` (`Features/AddRecord/Domain/...`):
    - `placeTypeID(for: NearbyPOI.Category) -> String` — `cafe`/`bakery` → `"cafe"` (bundled catalog has no `"bakery"` entry — closest semantic neighbour), `other` → `"other"` fallback.
    - `snappedPOI(from:pin:) -> NearbyPOI?` — closest POI within `snapRadiusMeters = 30` (mirrors `LocationDetailMapViewModel.poiSnapRadiusMeters` — `test_snapRadiusMeters_matchesDetailMapPickerSnap` pinned this contract).
    - 8 unit tests в `CoffeeTests/AddRecordPOIPlaceTypeMapperTests.swift`.

3. **Manual-pick path также derive'ит placeTypeID.** `LocationDetailMapViewModel` теперь tracks snapped POI's category в `private var snappedPOICategory`:
    - Установлен в `attemptSnapToPOI()` + `selectPOI(_:)` — pin sits within snap radius of cached POIs, либо юзер тапнул POI marker.
    - Очищается в `setCoordinates(_:)` когда pin moves away (no false stickiness when panning to a different street) и в `apply(searchResult:)` (search results don't carry structured POI category).
    - `select()` использует `AddRecordPOIPlaceTypeMapper.placeTypeID(for: snappedPOICategory)` если есть; иначе fallback на `fallbackPlaceTypeID` (renamed из `placeTypeID` field — отражает что это floor а не source-of-truth).
    - `AddRecordViewModel.setPlace(_:)` теперь also mirrors `place.placeTypeID` в `draft.placeTypeID` чтобы form-level field stayed in sync с производным от map'а place'ом.

4. **Address overlay redesign** (`AddRecordMapPreview` rewrite, ~120 LoC).
    - Удалены: «Tap to choose» capsule + «Pick a place on the map or search by name» placeholder text + отдельная address-row снизу карты. Address теперь живёт **на самой карте** — material capsule top-leading, name (если есть) + 2-line address.
    - Новый state: `isAutoDetecting: Bool` — drives "Locating you…" capsule (ProgressView + footnote text) во время auto-detect'а. Пустая карта без капсулы = «auto-detect не запускался / завершился без места», с капсулой = «жду GPS-fix», с address-капсулой = «место есть».
    - Pin glyph 30pt (был 28pt) — слегка увеличен для visual weight, всё ещё центрирован.
    - Высота 160pt (было 140pt) — больше воздуха под address overlay.
    - +1 l10n key `addRecord.place.locating` (Locating you… / Определяем место…). Удалены 2 sirota'ы: `addRecord.place.tapToChoose` + `addRecord.place.placeholder` (no callsites после redesign'а).

5. **Numpad sheet `.medium` detent.** `AddRecordPriceInputSheet`:
    - `.presentationDetents([.large])` → `.presentationDetents([.medium, .large])` — defaults to medium, large stays available для landscape / smallest device classes.
    - Numpad key height 56pt → 48pt + corner radius 14pt → 12pt + digit font 28pt → 24pt + icon font 22pt → 20pt — сжат под medium height budget без потери tap-target accessibility (48pt всё ещё ≥ Apple's 44pt minimum).
    - Amount display fonts 36/64pt → 28/52pt — сохраняет hierarchy (currency symbol smaller, amount dominant) но fits in compact vertical budget.
    - Spacers `lg → md/sm` для cumulative trim'а ~30pt.
    - Wallet «Add Funds» pad sits at the same height — Apple-native idiom вместо «open new full-screen page just to type one number».

**Файлы:**
- `Features/AddRecord/Domain/AddRecordPOIPlaceTypeMapper.swift` — **new**, pure-core (placeTypeID(for:) + snappedPOI(from:pin:) + snapRadiusMeters + fallbackPlaceTypeID).
- `Features/AddRecord/Presentation/AddRecordViewModel.swift` — `isAutoDetectingPlace` state + `autoDetectInitialPlaceIfNeeded()` method + `hasAutoDetectAttempted` guard + `setPlace(_:)` mirrors placeTypeID.
- `Features/AddRecord/Presentation/AddRecordView.swift` — `.task` runs `start()` + `autoDetectInitialPlaceIfNeeded()` in parallel; map preview gets `isAutoDetecting` arg.
- `Features/AddRecord/Presentation/AddRecordMapPreview.swift` — rewrite. Address overlay top-leading; locating capsule; tap-to-choose / placeholder removed.
- `Features/AddRecord/Presentation/AddRecordPriceInputSheet.swift` — `.medium`/`.large` detents; key/font shrunk.
- `Features/Location/Presentation/LocationDetailMapViewModel.swift` — `snappedPOICategory` tracking + `select()` derives placeTypeID via `AddRecordPOIPlaceTypeMapper`.
- `CoffeeTests/AddRecordPOIPlaceTypeMapperTests.swift` — **new**, 8 tests (placeTypeID for all 3 categories + fallback constant + snappedPOI happy/empty/out-of-radius + snap-radius constant pin).
- `CoffeeTests/AddRecordViewModelAutoDetectTests.swift` — **new**, 7 tests (happy path, no-POI fallback, POI failure swallow, caller-pre-filled skip, idempotency, permission-denied silent, geocode-failure silent).
- `Shared/Resources/Localizable.xcstrings` — +1 key (`addRecord.place.locating`), -2 keys (`tapToChoose`, `placeholder`).

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **`. 8 + 7 = 15 новых тестов зелёные. Полный test-suite зелёный (никаких regression'ов в LocationDetailMapViewModel / AddRecord / Calendar / GeoMap).

**Известные debt'ы** (новые в C96):
- `addrecord-place-type-overlap-c97` — auto-detect выставляет `draft.placeTypeID` (например, `"cafe"`), но в C97 wizard Step 3 у юзера будет slot для override'а. До C97 у юзера нет UI чтобы поменять auto-detected category (C95 убрал picker с page 1, C96 не вернул его обратно). Закроем как часть C97.
- `addrecord-c97-wizard-pending` — оставлен с C95. Photos / rating / notes pending Step 3 wizard'а.

**Открытые решения (новое):**
- **Live geocoding fallback for sim** — `GeocodingServiceMock` всегда возвращает `.fixture` (London). На симуляторе этого достаточно для смоука. На реальном iPhone live `Location.GeocodingService` impl должен быть зашит — нужно проверить, что `ServiceContainer.live()` использует `LiveGeocodingService` с `CLGeocoder`'ом (не Mock). Если ещё используется Mock в production — это не C96-блокер (auto-detect всё равно завершится с какой-то address'ой), но нужно зафиксировать в polish'е до Phase 9.

**Manual smoke (твой шаг):**
1. **Auto-detect happy path:** Open AddRecord на симуляторе с включенной location simulation (Debug → Location → Apple). Map должна показать "Locating you…" чип на ~1-2с, затем чип с address'ой (если live geocoder работает). На симуляторе `AddRecordView.viewModel.geocodingService` должен быть `LiveGeocodingService` (production wiring). Если address не появляется — проверь, что симулятор имеет network + сделай Settings → Privacy → Location Services → Coffee → While Using.
2. **Manual override:** даже после auto-detect, тапни map preview → push на detail map → можешь подёргать pin к другому месту → Select. Address на превьюшке обновится, `placeTypeID` тоже (если pin near POI — `cafe`, иначе `other`).
3. **Silent failure:** Settings → Privacy → Location → Coffee → Never. Open AddRecord → "Locating you…" должно появиться кратко → исчезнуть → map остаётся пустой (пусто, без error banner'а). Тапни map → manual flow работает как раньше.
4. **Numpad medium detent:** Tap price row → sheet открывается на medium height (~50% screen). Drag indicator виден сверху. Свайп вверх → sheet расширяется до large. Numpad keys всё ещё легко тапаются (48pt — больше чем Apple minimum 44pt). Amount display читаемый (52pt rounded).
5. **Place section без отдельной address-row:** scroll до Place section в форме — больше нет text'а под картой; вся address info теперь на самой карте в material capsule.

**Closes Phase 8.5 AddRecord overhaul part 2 of 3 (revised C96). Next: C97 (3-step wizard W3-A: «What did you have?» / «Pin the moment» / «Make it yours»).**

---

**Previous update:** 2026-06-01 — closed **C95** Phase 8.5 AddRecord part 1 (inline pickers + smart defaults + section icons + brand-amber CTA + place-type drop). Часть 1 из 3 пересмотренного AddRecord-overhaul'а (C95 → C96 → C97), сошедшегося после длинной дискуссии с user'ом (отвергли изначальные quick-templates pills + bottom-sheet pickers; пришли к Apple-native idiom'ам — inline wheels как в Clock «Repeat Every», 3-step wizard с question headlines в C97, auto-detect location в C96).

**Что поменялось в `AddRecordView` (page 1):**

1. **Drink + Size — inline wheel pickers вместо `NavigationLink` push'а.** До C95 оба rоw'а были «label + value + chevron» → tap → push на full-screen catalog picker. Каждое создание record'а тебе forced'ило пройти drink-pick + size-pick в two separate screens, даже если ты выбираешь одно и то же четыре дня подряд. После C95 row показывает текущий выбор справа (`displayName` для system типов, `<emoji> displayName` для custom — emoji-prefix визуально отличает user-created entries), tap раскрывает inline `Picker(.wheel)` под row'ом (~160pt height, native iOS Clock-style scroll), второй tap (или tap на другую секцию) collapse'ит. Только один picker открыт в любой момент (`@State expandedInlinePicker: InlinePicker?` — enum с двумя case'ами). Под раскрытой wheel'ой — отдельный «Manage all drinks» / «Manage all sizes» row с трailing chevron, ведущий на старый full-screen `DrinkTypeManagerView` / `DrinkSizeManagerView` (escape hatch для add/edit/delete custom items — нужен только power-юзеру, не блокирует mainline flow).

2. **Smart defaults — pre-fill с last-used значениями.** Новый pure-core `Features/AddRecord/Domain/AddRecordSmartDefaults.swift` (~40 LoC + 5 unit-тестов в `CoffeeTests/AddRecordSmartDefaultsTests.swift`). Apple «remember last choice» idiom (Calendar event default duration, Reminders default time, Mail signature) — НЕ statistical favourites (не пытаемся угадать «обычный заказ»), просто continue where the user left off. Logic: если caller передал value (Calendar's per-day prefill, GeoMap's city-prefill) → keep it; иначе fill с `lastRecord?.drinkTypeID` / `.drinkSizeID` / `.placeTypeID`; иначе fallback на bundled `"other"` для placeTypeID (drink/size остаются пустыми если у юзера нет history — он сам выберет). Wired в `HomeViewModel.makeAddRecordViewModel` через `AddRecordSmartDefaults.seeded(base:lastRecord:fallbackPlaceTypeID:)` — single point of injection, все entry-point'ы (Home + Calendar day-tap + GeoMap pin-tap + Settings) автоматически получают smart-default'ы без дублирования логики на call-site'ах.

3. **PlaceType row убран с page 1.** Решение после долгой дискуссии: place-type — это metadata для charts/insights (`favouritePlaceType`), но юзер очень редко знает «это café или restaurant» сходу — выбор felt mandatory но carried weak signal. Convergent fix: (a) C95 — drop row из page 1, default to `"other"` через smart-defaults (catch-all); (b) C96 — auto-derive из MapKit POI category когда reverse-geocoding попадает на known POI; (c) C97 — optional override slot в Step 3 wizard'а (рядом с rating/notes/photos). Юзер всё ещё может explicitly менять category, но это больше не blocking field'ом первого pass'а.

4. **Section headers — SF Symbols в brand-amber.** Каждая секция Form'ы (`drinkSection` / `sizeSection` / `priceSection` / `dateSection` / `placeSection`) теперь использует `sectionHeader(_ titleKey:, systemImage:)` ViewBuilder с inline glyph (`cup.and.saucer` / `mug` / `creditcard` / `calendar` / `mappin.and.ellipse` соответственно) tinted в `Color.app.brandAccent`. Раньше headers были plain text — Apple Settings / Health idiom (там headers с icon'ами активно используются для визуального anchoring scroll-position'а), у нас теперь то же. Cosy «coffee feel» — тёплый янтарь, не `accentColor`'ная синева.

5. **CTA — brand-amber pill вместо toolbar `Add` button'а.** До C95 confirm-action жил в `.toolbar` как plain text button «Add» (top-right). После C95 — большой `Capsule()` под формой, brand-amber fill (`Color.app.brandPrimary`), `textOnBrand` foreground, full-width minus horizontal padding'и. Disabled state (`!viewModel.canSubmit`) — fill через `brandPrimary.opacity(0.4)` + текст в `textOnBrand.opacity(0.6)`. Visible affordance, тактильнее (большой tap-zone), и подготавливает paths для C97 wizard'а (Step 1/2 → "Continue" pill, Step 3 → "Save" pill — uniform CTA design language через все три step'а).

**Localization (+3 keys):**
- `addRecord.section.size` ("What size?" / "Какой размер?") — section header text для нового size-секции (раньше size был частью drink section'а через NavigationLink, отдельного header'а не имел).
- `addRecord.drinkType.manage` ("Manage all drinks" / "Все напитки") — escape-hatch row под раскрытой drink wheel'ой.
- `addRecord.drinkSize.manage` ("Manage all sizes" / "Все размеры") — то же для size.

**Файлы:**
- `Features/AddRecord/Presentation/AddRecordView.swift` — heavy refactor: добавлены `expandedInlinePicker` state + private enum `InlinePicker`, `inlinePickerRow(...)`, `drinkTypeWheel`, `drinkSizeWheel`, `managePushRow(...)`, `sectionHeader(_:systemImage:)`, `addCTAPill`. Удалены: старый `pickerRow` helper и `placeType` row из `placeSection`. Doc-comment в шапке файла обновлён под post-C95 layout.
- `Features/AddRecord/Domain/AddRecordSmartDefaults.swift` — **new**, pure-core `enum AddRecordSmartDefaults` с `seeded(base:lastRecord:fallbackPlaceTypeID:)` + `defaultPlaceTypeID = "other"` constant.
- `Features/Home/Presentation/HomeViewModel.swift` — `makeAddRecordViewModel` теперь оборачивает `initialDraft` через `AddRecordSmartDefaults.seeded(...)` перед передачей в `AddRecordViewModel.init`.
- `CoffeeTests/AddRecordSmartDefaultsTests.swift` — **new**, 5 тестов (last-record fill / caller-pre-filled fields preserved / unrelated fields preserved / fallback на "other" / empty-string treated as unset).
- `Shared/Resources/Localizable.xcstrings` — +3 keys (см. выше).

**Build + tests:** `** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **`. Все 5 новых `AddRecordSmartDefaultsTests` зелёные. Полный test-suite зелёный (никаких regression'ов в HomeViewModel / AddRecord / Calendar / GeoMap test'ах).

**Известные debts (новые в C95):**
- `addrecord-c97-wizard-pending` — после C95 page 1 содержит mandatory fields (drink + size + price + date + place) + `placeType`-default-`other`. Optional fields (photos / rating / notes / placeType-override) пока **не реализованы** в форме — старые `photoSection` / `ratingSection` / `noteSection` / `placeTypeSection` либо удалены, либо ждут wizard'а. Сразу после C96 (auto-detect location) идём в C97 — 3-step wizard chain «What did you have?» / «Pin the moment» / «Make it yours» с question headlines, hero blocks, 3-dot step indicator. **До C97 юзер не может прикрепить photo / rating / note из mainline flow** — единственная regression этой части C95-C97 chain'а; временное окно ~1 сессия.
- `addrecord-c96-numpad-medium-detent` — price input всё ещё открывается как full-screen sheet (numpad). C96 сожмёт его до `.medium` detent'а, чтобы не выпадать с page 1 в отдельный screen.

**Открытые решения (новое):**
- **Inline wheel sections support** — в C95 wheel'ы рендерят flat list `userDrinkTypes + bundled drinkTypes` (либо `userSizes + bundled sizes`) без visual separator'а между custom и bundled. SwiftUI `Picker(.wheel)` не поддерживает sections natively. Если manual smoke покажет confusion — варианты: (a) emoji-prefix только у custom items (уже сделано в `displayName` для row'а — можно extend на wheel rows), (b) duplicate'ить «── Custom ──» / «── Standard ──» как noop pseudo-rows (gross), (c) перейти на `Menu` с Section'ами (теряем wheel UX). **Решение перед C97: пропустить, если smoke не вскроет проблему — emoji-prefix custom items уже даёт визуальный distinction.**

**Manual smoke (твой шаг для проверки):**
1. **Open AddRecord** из Home `+` button. **Expected:** форма открывается с pre-filled drink+size (если есть history) + brand-amber CTA pill «Add coffee» внизу. Section headers с цветными glyph'ами (cup-and-saucer / mug / creditcard / calendar / mappin).
2. **Tap drink row** (right-side показывает текущее selection). Раскрывается inline wheel ~160pt с native scroll. Под wheel'ой — «Manage all drinks» row с chevron'ом. Tap drink wheel value → row collapse'ится автоматически.
3. **Tap size row** → drink wheel collapse'ится, size wheel раскроется. Только один picker открыт в любой момент.
4. **Tap «Manage all drinks»** → push на старый `DrinkTypeManagerView` (catalog edit screen). Add custom drink → back → новый drink виден в wheel'е (с emoji-prefix отличающим его от bundled).
5. **Smart defaults sanity check:** add record A (drink=Espresso, size=Small) → close → re-open AddRecord → drink+size должны быть Espresso+Small уже (не первый bundled item).
6. **PlaceType больше нет на page 1** — никакой row'и между Date и Place sections. Создание record'а сохраняет `placeType="other"` (default).
7. **CTA disabled state:** очисти price → CTA pill становится полупрозрачной + tap не работает.
8. **Russian Dynamic Type stress test:** Settings → Accessibility → Larger Text → maximum → AddRecord должен корректно scroll'иться, wheel'ы не должны pasted'ить layout.

**Closes Phase 8.5 AddRecord overhaul part 1 of 3 (revised C95). Next: C96 (geo auto-detect on appear + numpad medium detent), C97 (3-step wizard).**

---

**Previous update:** 2026-05-31 — closed **C94** Phase 8.5 issues #2 (deferred) + #3 (AccountHeader polish).

**#2 — right-side decoration: deferred (no-op).** Изначально план говорил «выбрать F/G/H/I/J/K вариант» (streak-pill / today-pill / lifetime-pill / settings-gear / mini-avatar / combo-pill). После обсуждения юзер заметил что **длинные firstName + lastName** (например, реальное "Прикодько" / "Andreas Müller-Schmidt") заполнят правую часть identity row сами по себе — добавление trailing-decoration'а конкурировало бы за тот же пиксельный бюджет и forced'ило бы compress-fight на длинных именах. Решение: ничего не класть в правый слот в C94. Если manual smoke на реальных длинных именах покажет что глаз всё ещё видит «empty area» — переоткроем в полировочном C94.x с одним из вариантов F-K. Phase 8.5 issue #2 закрыт как **«осознанно пропущен»**, не как «сделан».

**#1 — secondary line collapse (M2).** До C94 identity-блок имел 3 текстовые строки: name (`title2.rounded.bold`) → country `🇷🇺 Russia` (subheadline textSecondary) → `Member since April 2026` (footnote textSecondary). Country и member-since были на двух разных шрифтах но одинаковом `textSecondary` цвете — глаз слепливал их в одну квази-секцию. **C94** схлопнул две нижние строки в одну dot-merged: `🇷🇺 Russia · since April 2026` (subheadline). Apple Settings → Apple ID inline-metadata idiom (там `iCloud · Family · 200 GB` примерно так же разделены `·`).

- Новый l10n key `home.identity.countryAndSince %@ %@` → `"%1$@ · since %2$@"` (EN) / `"%1$@ · с %2$@"` (RU). RU использует строчное `с` (после dot'а sentence-case не нужен — dot уже отбивает clause boundary).
- Старый key `home.identity.memberSince %@` сохранён как **fallback** на случай legacy-профиля без `countryCode` (CountryCatalog.find возвращает nil) — в этом случае рендерится как было ("Member since X" / "С нами с X"), без стрейного leading dot'а.
- `lineLimit(1)` + `minimumScaleFactor(0.8)` на dot-merged варианте — на больших Dynamic Type'ах строка усаживается до 80% вместо переноса на вторую строку (теряет смысл схлопывания).

**#3 — section divider (V4).** Юзер отказался от текстового заголовка ("Achievements" / "Достижения"). Решение **V4** — 0.5pt `borderSubtle` hairline между identity и strip'ом, без текста и без отдельной 'See all' button'ы. Strip оставляет существующую trailing chevron-chip (`AchievementStripView.ViewAllChip`) как единственную "open all" affordance — уже работающий tap-target, нет смысла дублировать его текстовой кнопкой. Apple Settings inset-divider idiom: тонкая линия — это и есть section boundary, без слова.

- Hairline bleed'ит к обеим краям screen'а (`-AppSpacing.lg` horizontal padding) — тот же стиль что и нижний edge AccountHeader'а.
- VStack(spacing: 0) + per-row paddings вместо `spacing: AppSpacing.md` — divider занимает 0.5pt в gap'е между identity и strip'ом, общий вертикальный rhythm не меняется (md before, md after).
- AchievementStripView не тронут — его hosting контракт остался идентичным, тестам / preview'ам не нужны правки.

**Файлы:**
- `Features/Home/Presentation/AccountHeader.swift` — body VStack restructured, secondaryLines collapsed, doc-comment ASCII обновлён.
- `Shared/Resources/Localizable.xcstrings` — +1 new key (`home.identity.countryAndSince`), доковано comment'ом для translator'ов.

**Build + tests:** `BUILD SUCCEEDED`. Никаких новых тестов — изменение чисто-визуальное в layout/copy слое; existing `HomeMemberSinceFormatter` тесты ловят date-formatting сами по себе. Preview'ы (`AccountHeaderPreviewFixtures.profile` с countryCode "RU" + createdAt 90 дней назад) рендерят новый dot-merged вариант automatically.

**Известные debt/изменения:**
- **Sirota l10n keys** (унаследованные с C93): `home.insights.{kind}.hero.headline` / `.hero.sub` для kinds которые не cross-используются tile'ом + `home.insights.lifetime.tile.spent`. Не критично — runtime не ломают. Оставлены до отдельного C94.x cleanup pass'а.
- **#2 right-side decoration deferred** (см. выше). Если smoke реальных длинных имён покажет необходимость — переоткрываем как C94.1 с конкретным вариантом из F-K.

**Manual smoke (твой шаг для проверки):**
1. Открой Home tab. **Expected layout:**
   ```
   [56pt avatar]   Andrei Prikhodko
                   🇷🇺 Russia · с апреля 2026          ← новая dot-merged строка (RU)
   ───────────────────────────────────────────         ← 0.5pt hairline divider
   [achievement strip slots] →
   ```
2. **Long name stress test:** в Settings → Account замени firstName/lastName на что-то подлиннее ("Александр Прикодько-Иванов") → identity row должен корректно truncate'ить name (lineLimit(1) + minimumScaleFactor 0.7) и НЕ толкать secondary line вправо.
3. **Edge case — пустой countryCode:** если у юзера старый профиль с пустым `countryCode`, secondary line должен показывать просто "Member since April 2026" / "С нами с апреля 2026" (без leading dot'а). Покрыто branch'ем в `secondaryLines` ViewBuilder'ом.
4. **Hairline visibility:** в обоих theme'ах (light + dark) divider должен быть subtle but visible — `Color.app.borderSubtle` уже подобран с этим расчётом, но проверь light theme на симуляторе.
5. **VoiceOver:** `accessibilityElement(children: .combine)` на HStack'е flag+text gives one combined string ("Russia · since April 2026"). ОК для swipe'а через identity row → читается как один блок.

**Closes Phase 8.5 task #3 (achievement strip section affordance, sans text header)** + Phase 8.5 task #2 закрыт как deferred-by-design.

---

**Previous update:** 2026-05-31 — closed **C93** Phase 8.5 issue #7 (Home tiles unified full-width template). До C93 insight zone имел три разных chrome'а — `HomeInsightHero` (full-width brand-tinted hero card), `HomeInsightTile.compact/.wide` (96pt 2-col grid cell + span-2 orphan row), `HomeLatestSipFooter` (full-width record-shaped footer) — для одной семантической единицы "fact about your coffee life". Глаз вынужден был перенастраиваться на каждый tile. **C93** коллапсит все non-latestSip insights на единый full-width strip по форме `HomeLatestSipFooter`'а.

**Template (`HomeInsightTile`, переписан на ~165 LoC):** HStack с 44pt brand-tinted icon-chip (Circle + `brandPrimary.opacity(0.10)` fill + 22pt SF Symbol) → VStack(eyebrow=footnote.semibold uppercase / primary=body.semibold / optional secondary=footnote textSecondary) → optional trailing value (body.semibold, monospaced для numeric) → 13pt chevron textTertiary. `surfaceRaised` background, `AppShape.lg`, soft shadow — ровно тот же chrome что у `HomeLatestSipFooter` чтобы tiles читались как siblings. Высоты ~64pt (без secondary) ↔ ~76pt (с secondary), три-line collapse и трёх-line full layout живут в одном scroll rhythm'е.

**Mapping per kind в `HomeInsightContentBuilder.tile(...)` после C93:**
- **lifetime** — primary=`X cups` (numeric), secondary=nil, **trailing**=`{spent}` (numeric). Two-number glance, third line = шум.
- **favouriteDrink** / **favouriteCity** / **favouritePlaceType** — primary=name, secondary=`X of Y cups · Z%` (переиспользует `home.insights.{kind}.hero.sub` ключи), trailing=nil. Share уже в secondary.
- **biggestSpend** — primary=drink name, secondary=`{city} · {relative date}` (fallback на date-only когда city отсутствует), **trailing**=convertedPrice (numeric).
- **bestRatedDrink** — primary=name, secondary=`%@★ across %lld ratings` (переиспользует hero.sub), **trailing**=`★ X.X` (numeric).
- **currentStreak** — primary=`X days in a row` (numeric, plural-aware), secondary=`longest: Y` (active < longest) | "personal best" (active == longest) | nil (broken/zero), trailing=nil.
- **timeOfDayPattern** — primary=bucket name, secondary=`X% of cups`, trailing=nil.
- **latestSip** — defensive fallback (рендерится `HomeLatestSipFooter`'ом, не tile'ом): primary=drink, secondary=relative date, **trailing**=record price.

**TileContent.Trailing** — новый nested struct (`text: Text`, `isNumeric: Bool`). Только 4 kind'а из 8 несут trailing — там где есть "secondary number that belongs to the headline" (price / spent / rating / record price). Остальные пять (share-style + streak) держат свои числа в secondary line, чтобы две процента не наезжали на одну строку.

**HomeView.insightZone** упростился с 3-slot stack (hero / grid / footer) до плоского VStack из `HomeInsightTile`'ов в priority order + `HomeLatestSipFooter` в конце. Удалены `HomeInsightHero.swift` (94 LoC) + `HomeInsightGrid.swift` (115 LoC). Из `HomeInsightContentBuilder` удалены `HeroContent` + `hero(...)` builder (~140 LoC) — если Phase 9 widget / AppIntents preview захочет hero-shape обратно, восстанавливается из git history.

**Зачем держать `HomeLatestSipFooter` отдельным компонентом, а не пихать latestSip в `HomeInsightTile`:** drink-specific avatar (emoji для custom drink'а / asset image для system типов с iconAssetName / SF Symbol fallback) — это **content** record'а, а не chrome. Если бы тащили в общий tile, body тайла должен был бы branch'иться на insight kind для icon rendering — leaky abstraction. Visual-rhythm-wise footer уже совпадает с unified tile'ом 1:1 (тот же 44pt disc, тот же eyebrow / primary / secondary / trailing layout), так что глаз всё равно читает их как одну семью.

**Тесты (новых 7) — `CoffeeTests/HomeInsightContentBuilderTileTests.swift`:**
- `test_lifetime_trailingIsTotalSpent_secondaryNil` — lifetime carries trailing, drops secondary.
- `test_biggestSpend_trailingIsConvertedPrice` — secondary = `{city} · {date}`, trailing = price.
- `test_biggestSpend_secondaryFallsBackToDate_whenCityMissing` — graceful degradation.
- `test_bestRatedDrink_trailingCarriesAverage` — trailing = `★ X.X`, secondary = ratings line.
- `test_latestSip_defensive_trailingIsRecordPrice` — defensive fallback shape сохраняет price.
- `test_shareKinds_haveNoTrailing` — favouriteDrink/City/PlaceType/timeOfDay все 4 без trailing.
- `test_currentStreak_neverHasTrailing_secondaryReflectsRun` — three-state secondary (longest/personal-best/nil).

Тесты deliberately проверяют только **shape** (presence/absence of trailing, isNumeric flags), не localised copy — последняя живёт в xcstrings и покрывается evaluator-shape тестами. **Полный test-сьют зелёный** (`HomeInsightContentBuilderTileTests` 7/7 + `HomeInsightEvaluatorTests` 41/41 в одном run'е, +все остальные suite'ы).

**Build:** `** BUILD SUCCEEDED **`. Никаких manual-Xcode-edit'ов — synchronized groups автоматически забрали удаление двух файлов и добавление одного теста.

**Известные debt/изменения:**
- L10n keys `home.insights.{kind}.hero.headline` / `home.insights.{kind}.hero.sub` остались в xcstrings — `tile(...)` builder теперь переиспользует hero.sub'ы для secondary line'ов в favouriteDrink/City/PlaceType (тот же текст работает на body-line scale). headline-keys остались sirota'ми (использовались только удалённым `hero(...)`-билдером); удаление их = отдельный l10n cleanup pass, отложено в "Открытые решения" чтобы не размазывать C93 ещё на 200 строк рефакторинга xcstrings.
- `home.insights.lifetime.tile.spent` ключ остался unused (lifetime trailing теперь использует `Money.formatted()` напрямую без l10n template'а — нет необходимости в "%@ spent" suffix'е, цифра самодостаточна в trailing slot'е). Same — отложено в xcstrings cleanup pass.

**Открытые решения:**
- **L10n cleanup pass** (полировочный шаг C93.1, opcjonalно): убрать sirota-keys (`home.insights.{kind}.hero.headline`, `home.insights.{kind}.hero.sub` для kinds которые не cross-используются tile'ом, `home.insights.lifetime.tile.spent`). Стоимость: ~20-30 минут python-скриптинга по xcstrings. Польза: чистый каталог. Не критично — sirota-keys не ломают runtime и не замедляют resolver. **Решение перед C94: пропустить, если C93 manual smoke не вскроет необходимость менять копи tile'ов.**
- **Mini-charts в tile'ах** (отвергнуто): спека C93 упоминала per-insight chart slot (mini-bar / sparkline / heatmap) на bottom'е tile'а высотой 140pt. После анализа отвергнуто как (а) дублирующее detail-sheet чарты которые уже работают, (б) либо нечитаемые в 32pt-формате, либо съедающие 1120pt scroll vs 608pt у flat'а. Если manual smoke C93 покажет что без glance-charts теряется ценность — переоткроем как C93.2.

**Manual smoke checkpoint (твой шаг для проверки):**
1. Билд + open Home tab. **Expected:** все insight'ы рендерятся как vertical stack of full-width strip'ов с одинаковым 44pt icon-chip'ом слева и chevron'ом справа. Lifetime / Biggest Spend / Best Rated Drink / Latest Sip имеют trailing-value на правой стороне (totalSpent / price / "★ X.X" / record price). Favourite Drink / City / Place Type / Time-of-Day / Streak имеют только text-stack без trailing.
2. Tap'ни любой tile → должен открыться `HomeInsightDetailSheet` (как раньше). Tap latestSip → детальная карточка записи, как до C93.
3. Сверху вниз scrollи список — visual rhythm должен быть монотонный (никаких "вот hero на брэнд-tint", никаких 2-col grid orphans). Latest Sip смотрится сиблингом верхних tile'ов, не выпадает.
4. Long Dynamic Type (Settings → Accessibility → Display & Text Size → Larger Text → maximum) — primary line должен корректно усаживаться на 0.7x минимум, eyebrow на 0.85x. Без clip'инга и без push-down layout'а.

**Closes Phase 8.5 task #7 (unify Home tiles на LatestSip-shaped template).**

---

**Previous update:** 2026-05-31 — closed **C92** Phase 8.5 issues #1 + #4 (Account merge + Google avatar passthrough). C91 closed earlier today as **not-reproduced** после manual smoke на чистом аккаунте — celebration overlays корректно показываются для всех 8 ачивок без race с AddRecord sheet (юзер прокликал каждый trigger).

**C92 — Account merge.** Два entry-point'а в одну surface: до C92 редактирование профиля жило в модальном `EditProfileSheet` (открывался из Home avatar tap **и** из Settings → Account → "Edit profile" row), а Sign Out / Delete Account — в `AccountDetailView` push-view (Settings → Account drill-down). Получалось три chrome'а (sheet form / push hero+cards / sheet form again) для одного смыслового концепта "manage my account". Merged в **один** `AccountView` push view (`Features/Profile/Presentation/AccountView.swift`, ~530 LoC) по Apple Settings → Apple ID pattern.

**Layout (single Form, push):** identity hero (88pt avatar + display name + country flag + member-since) → IDENTITY section (firstName/lastName TextFields) → REGION section (country + currency picker drill-down rows, переиспользует `CountryPickerSheet` / `CurrencyPickerSheet`) → SESSION section (Sign Out + Delete Account, `role: .destructive`). Toolbar: ✓ confirmation button (active только когда draft valid && `hasChanges`); save попывает back на parent (Apple Settings pattern). Sign Out / Delete вызывают closure'ы — auth stream tear-down автоматически unmount'ает view. Save error / delete error / requiresRecentLogin — все три alert/dialog'а перенесены 1:1 из удалённых файлов.

**Wiring:** `HomeView.init` теперь принимает `onSignOut` + `onDeleteAccount` (обе closure'ы flow'ят из `RootView` → `MainTabView` → `HomeView`); `MainTabView.body` пробрасывает их и в Home, и в Settings. `HomeView.isPresentingEditProfile` (`.sheet`) → `isPresentingAccount` (`.navigationDestination(isPresented:)`) — push на NavigationStack уровне Home, как Apple Music "now playing card". `SettingsTabView.accountSection` — `NavigationLink` теперь destination = `AccountView` вместо `AccountDetailView`. Удалены: `EditProfileSheet.swift` (15.8 KB) + `AccountDetailView.swift` (15.8 KB).

**#4 Google avatar passthrough.** `UserProfileDraft.avatarURL: URL?` — новое stored property, threaded в `build(...)`. `RootView.seededDraft(for:)` теперь передаёт `user.photoURL` в draft (наравне с already-existing displayName parsing). Цепочка: AuthUser.photoURL → UserProfileDraft.avatarURL → UserProfile.avatarURL → Firestore. Apple sign-in / email sign-up отдают `photoURL = nil` (Apple privacy guideline), draft остаётся nil-safe. На render'е `AccountView.avatarView` использует `AsyncImage(url:)` с initials-disc fallback'ом — пустой URL/network failure плавно деградирует на брэндированную disc'у. Hero на `AccountView` 88pt, `AccountHeader` (Home) 56pt — оставлены inline (3-й call-site появится в C93/C94, тогда extract'нем `UserAvatarView`).

**l10n consolidation.** `editProfile.*` (12 ключей) + `settings.account.*` (12 ключей) → `account.*` (20 ключей) namespace. Drop'нуто 25 legacy ключей, +1 fresh (`account.save.a11y` для VoiceOver на toolbar ✓). `account.title` overridden на "Account" / "Аккаунт" (раньше `editProfile.title` был "Edit profile"; нав-title теперь однообразно говорит "Account" из обоих entry-point'ов). Сохранены `settings.account.row` ("Account" — label SettingsTabView'ой row'ы) + `settings.section.account` ("Account" header). EN/RU обновлены атомарно через скрипт.

**Тесты (новых 3):**
- `UserProfileDraftTests.test_build_threadsAvatarURLFromDraft` — draft.avatarURL=GoogleURL → build → profile.avatarURL == draft.avatarURL.
- `UserProfileDraftTests.test_build_avatarURLNil_whenDraftHasNone` — Apple/email sign-in path; nil-safe.
- `ProfileSetupViewModelTests.test_submit_persistsAvatarURL_whenSeeded` — full submit cycle с seeded URL → `UserProfileServiceMock.loadProfile` возвращает persisted `avatarURL`. Coverage = end-to-end (RootView → wizard → service).
- Полный test suite зелёный (`** TEST EXECUTE SUCCEEDED **`).

**Build:** `** BUILD SUCCEEDED **` после fix'а двух preview-блоков `HomeView` (отсутствовали новые args). Никаких manual Xcode-project edits — synchronized groups автоматически забрали удаление двух файлов.

**Известные debt:**
- `firebase-storage-blaze-blocked` (existing): user-initiated avatar editing всё ещё gated. Когда Storage откроется, в `AccountView` добавится edit affordance (camera badge на hero, как в `AvatarPicker`).
- Doc-comment refs на `EditProfileSheet` / `AccountDetailView` остались в `HomeViewModel.swift`, `ChartsView.swift`, `MyCatalogsViewModel.swift`, `BaseCurrencyDetailView.swift`, `AppearanceDetailView.swift` — это "this pattern was first used in X" архитектурные пойнтеры, не активные dependencies. Будущие grep'ы найдут эту C92-запись + оставшиеся mentions, не путаясь.

**Manual smoke checkpoint:** см. ниже.

---

**Previous update:** 2026-05-31 (earlier today) — closed **C90 (= C90.a + C90.b)** Phase 8.5 issues #5/#18/#19. C90.a поставил `[C90]`-prints в pipeline и juser сделал repro Home→Add→Cal→Add×3→Delete. Логи дали кристально-чистый root cause за один pass; C90.b — fix.

**Что показали логи (главное):**
```
[C90] Home.observeRecords EXIT          ← Home stream умер при switch на Calendar
[C90] Home.start CALLED hasStarted=true ← возврат на Home → start() no-op
[C90] Cal.observeRecords EXIT           ← Cal stream умер при switch на Home
[C90] Cal.start CALLED hasStarted=true  ← возврат → no-op
[C90] Add.submit CREATE SUCCESS         ← запись в Firestore прошла
                                        ← но FRR.snapshot НЕ зафайерил (нет listener'а!)
```

**Root cause:** `iOS 18 TabView` отменяет `.task { await viewModel.start() }` хост-вьюхи когда tab уходит из видимости. Отмена → `for await snapshot in observeAll()` exit'ит → `AsyncStream.onTermination` → `listener.remove()` → Firestore-listener полностью отвязан. Возврат на tab → `.task` re-fires → но `start()` гейтится `guard !hasStarted else { return }` → no-op → новый listener не создаётся. После одного round-trip Home→Cal→Home→Cal **оба listener'а** удалены, никто не слушает Firestore. Add/Delete уходят на сервер успешно, snapshot никем не подхватывается → UI замёрз до kill+relaunch. Это и причина `Pricest cup` показывающего удалённую запись (#19): Home stream мёртв, insights не пересчитываются.

**Fix C90.b — split bootstrap from observation.** `start()` остаётся entry-point из `.task`, но теперь:

- **One-time bootstrap** (гейтится `hasBootstrapped`) — `loadFXSnapshot(isInitial: true)` + `loadCelebratedIDs(...)` (для Home), `preferences.loadAll()` (для Charts). Запускается только на первом cycle; на повторных — instant skip (VM identity stable, FX snapshot и preferences уже в memory). Pull-to-refresh покрывает legitimate FX re-fetch без необходимости делать это на каждом tab-возврате.
- **Always (re)launch observation streams** — `async let recordsLoop = observeRecords()` запускается на каждом cycle. Когда host's task отменяется, loops exit'ят чисто, `onTermination` удаляет listener. Когда `.task` re-fires — fresh listeners.

**Затронутые VMs (4 штуки, идентичный паттерн):** `HomeViewModel`, `ChartsViewModel`, `CalendarTabViewModel`, `GeoMapTabViewModel`. У всех `private var hasStarted = false` → `private var hasBootstrapped = false` (либо удалён вовсе для Cal/GeoMap, у которых не было one-time bootstrap'а — там `start()` стал просто launcher'ом параллельных streams). Ни одна сигнатура call-site'а не поменялась — `HomeView.task { await viewModel.start() }` работает identical, просто теперь корректно реагирует на cancel/restart.

**#19 (Big Spender stickiness) fix.** `AchievementDetailSheet` уже использует `isEarned = progress.isUnlocked || wasCelebrated` (с C82); `AchievementStripView` + `AchievementGridTile` — нет, рендерили raw `progress.isUnlocked`. После удаления самого дорогого кофе lifetime spend опускался ниже threshold'а → strip-slot обратно становился locked, а detail-sheet всё ещё показывал "Earned" (визуальный конфликт). Fix:

- `AchievementStripView` получает `celebratedIDs: Set<String> = []` параметр. `AchievementSlotView` (private) теперь принимает резолвленный `isEarned: Bool`. Все места где раньше было `progress.isUnlocked` (background, cornerPip glyph, a11yValue) — теперь смотрят на `isEarned`.
- `AchievementGridTile` получает `wasCelebrated: Bool = false`. Same pattern: `isEarned = progress.isUnlocked || wasCelebrated` управляет gradient/icon/badge/progressBlock visibility.
- Новый pure helper `Array<AchievementProgress>.sortedEarnedFirst(celebratedIDs:)` в `AchievementStripView.swift` — group order: earned-cluster (live unlock OR sticky-celebrated) first, locked tail second, within-group order preserved (так sticky-celebrated `bigSpender` поднимается в head'е strip'а вместо демоции в locked-хвост).
- `AccountHeader` + `AllAchievementsView` пробрасывают `viewModel.celebratedIDs` сверху вниз. `HomeView` подцепляется в обоих call-sites'ах. Default `[]` в init'ах сохраняет previews/тесты на legacy-rendering без необходимости тащить `UnlockEventStore`.

**Cleanup (C90.a → revert).** Все `#if DEBUG print("[C90] ...")` удалены из `HomeViewModel`, `CalendarTabViewModel`, `AddRecordViewModel`, `FirestoreRecordRepository`. `addSnapshotListener(includeMetadataChanges: true)` → `addSnapshotListener` (production-default; metadata firings нужны были только для diagnostic'а).

**Тесты (новых 7):**
- `HomeViewModelTests.test_start_rebindsObservation_afterTaskCancellation` — regression coverage прямого root-cause: cycle 1 (start → wait → cancel) → mutation на repo вне observation → assert VM не видит → cycle 2 (`start()` снова) → assert VM теперь видит mutation. Без fix этот тест падает на втором assert (start no-op'ался + Mock'овский observer был removed).
- `AchievementStickyEarnedTests` (6 тестов) — pure-core helper `Array.sortedEarnedFirst(celebratedIDs:)`: empty set fall-back, celebrated-but-locked promotion, input-order preservation within groups, dual unlock+celebration no double-count, celebrated-already-unlocked no-op, unknown-id graceful ignore.

**Билд:** xcodebuild build success. Полный test-сьют зелёный.

**Manual smoke** (твой шаг для проверки): repro прежний кейс — `Home → Add → switch to Cal → Add #1 #2 #3 → switch back to Home`. Ожидание: каждое добавление мгновенно видно на обеих вкладках, точки в календаре появляются для всех записей, на Home cup-counter растёт. Затем: `swipe delete` любых трёх записей подряд из Cal → Home insights должны мгновенно отражать удаление (включая `Pricest cup`, который теперь корректно перекомпилируется при изменении records). Для #19: если у тебя сейчас `Big Spender` с замочком на strip'е но "Earned" в detail sheet'е — после билда strip-слот тоже должен показывать unlocked-визуал (gold medal pip, brand-primary fill).

**Closes Phase 8.5 tasks #5, #18, #19 полностью.**

---

**Previous update:** 2026-05-29 — closed **C89.5** (FX pipeline pivot Cloud-Function → client-side fetch). Manual smoke на C89 (попытка `firebase deploy --only functions:fxRefresh`) упёрлась в **`firebase-storage-blaze-blocked` debt** (строка 202 этого файла): Firebase Console потребовала Blaze plan для включения `artifactregistry.googleapis.com`, который нужен для деплоя Cloud Function, а карта пользователя Google billing не принимает. Я должен был спросить про Blaze в начале C89 (workflow rule прямо это требует) — этого не сделал, что и привело к dead-end после готового merged C89-кода.

**Audit изменил архитектурный план целиком:** при чтении iOS-консьюмеров обнаружилось, что `ChartsViewModel.loadFXSnapshot()` (line 705) дёргает только `fxService.latestSnapshot()`. Никто из production-кода не вызывает `fetchSnapshot(forISODate:)`. То есть исторический архив в `/fx/{date}` Firestore — это infrastructure, которую мы построили в C49–C52, но никто не ел. А `https://cdn.jsdelivr.net/.../currencies/eur.json` — публичный CDN, без API-key, бесплатно навсегда, multi-region anycast (= reliability сильнее самописного Cloud Function'а). Итог: client-side fetch покрывает все наши use-case'ы, **снимает зависимость от Blaze plan** для FX вообще, упрощает архитектуру (одна data source, не две).

**Изменения:**

1. **Новый `Features/FX/Data/CurrencyAPIClient.swift` (~340 LoC).** Swift-зеркало `functions/src/fx/currencyApi.ts` из C89 — same provider, same allowlist, same response shape, теперь только на клиенте. Структура:
   - `CurrencyAPIClient` protocol + `LiveCurrencyAPIClient` impl с **dual-CDN failover**: jsDelivr primary → Cloudflare Pages fallback на network-class ошибку (DNS, TLS, non-2xx, timeout). Malformed-response (parse-fail) НЕ retry'ится через fallback — same source feeds both endpoints, surface'ится immediately чтобы cache layer мог fall back на stale.
   - `CurrencyAPIResponseParser.parse(data:base:fetchedAt:)` — pure parser, exposed for tests. Reads JSON via `JSONSerialization`, filters to `ActiveFiatCurrencies.codes` (~155 ISO 4217 active fiat — крипта/металлы/deprecated/Crown-deps дропаются), uppercase keys, drops base self-reference (`eur:1`), throws `CurrencyAPIError.malformed(_:)` с field-path detail.
   - `ActiveFiatCurrencies.codes: Set<String>` — **byte-for-byte mirror** TS-allowlist'а из `currencyApi.ts`. Comment cross-references TS файл — keep both in sync если когда-нибудь добавим missing currency.
   - **Decimal-precision preservation:** rates конвертятся `NSNumber` → shortest-decimal-string (`String(format: "%.10g", _:)`) → `Decimal(string:)`. Для нашей precision (8 десятичных знаков max в feed'е) это даёт exact источник без binary-decimal lossy step'а. Покрыто `test_parse_preservesUpstreamDecimalPrecision`.
   - **Test injection:** `Fetcher` typealias `(URL) async throws -> (Data, HTTPURLResponse)`, default — URLSession-based, тесты подставляют closure возвращающую canned data. Без URLProtocol-stub dance.

2. **Новый `Features/FX/Data/RemoteFXService.swift` (~280 LoC).** `FXService` impl с UserDefaults cache layer:
   - **Fresh-cache short-circuit** (cache age < TTL): returns cached snapshot без network round-trip. TTL = 24h по умолчанию (matches upstream daily publication cadence).
   - **Stale-fallthrough policy:** если cache > TTL — пробуем fetch. Success → write cache → return new. **Failure (network OR parse) с stale-cache → return stale anyway** + log notice (better stale rates than no rates).
   - **Cold path** (no cache): fetch required. Failure → throw `FXServiceError.offline` (та же error surface что у `FirestoreFXService`, error-handling в Charts/HomeViewModel не меняется).
   - **`fetchSnapshot(forISODate:)` best-effort:** возвращает cached snapshot iff его `date` matches requested ISO, else `.notFound`. Production-callers'ов нет, поэтому historic API — protocol parity для будущих use-cases.
   - **`UserDefaultsFXSnapshotCache`** persistence layer. Schema versioned key (`"FX.cache.v1"`) — bump if envelope changes incompatibly. Rates store'ятся как `[String: String]` (Decimal-string), НЕ как plain `Decimal: Codable` — иначе round-trip пошёл бы через Double и потерял бы 8-decimal precision (regression-test `test_userDefaultsCache_preservesDecimalPrecisionThroughEncode` ловит это).
   - **`InMemoryFXSnapshotCache` + `CurrencyAPIClientMock`** в `#if DEBUG` для тестов. Tracking `fetchCount` / `writeCount` / `readCount` для assertion'ов.

3. **`ServiceContainer.live()` swap.** `fxService: FirestoreFXService()` → `fxService: RemoteFXService()`. Inline-comment ссылается на C89.5 + причину pivot'а. **`FirestoreFXService.swift` намеренно остался в codebase** как dead production code — easy revert если backend-pipeline когда-нибудь вернётся (и Blaze разблокируется). Никаких изменений в `ChartsViewModel` / `HomeViewModel` / `RecordsSheet` / тестах — `FXService` protocol тот же.

**Тесты:** новый `CurrencyAPIClientTests.swift` (22 тестов): pure parser correctness (valid + крипта/металлы/deprecated filter + decimal precision + lowercased base + malformed shapes), live client URL routing (primary → fallback на 5xx / timeout, no fallback на malformed body, network error на double-fail), URL builders, allowlist contracts (popular picks включены, металлы/pre-EUR/Crown-deps исключены). Новый `RemoteFXServiceTests.swift` (16 тестов): fresh-cache short-circuit (no fetch), stale-cache → fetch → persist, stale-fallthrough на network/malformed failure, cold-path → offline error, TTL boundary edge case (`age == TTL` → stale), `fetchSnapshot(forISODate:)` best-effort lookup (date match → return / non-match → notFound), UserDefaults round-trip (всех полей + Decimal precision regression-test). **Все 70 FX-тестов** (22 + 16 + 13 + 12 + 7) зелёные за <100ms.

**Решение оставить TS-код в `functions/src/fx/`:** код корректный, тесты в `functions/` зелёные, удаление = ~500 LoC + отдельный C для cleanup. Оставлен на месте с phase-status пометкой как dead code; revert path'ы:
- Если когда-нибудь Blaze разблокируется — деплой через `firebase deploy --only functions:fxRefresh` + swap в `ServiceContainer.live()` → `FirestoreFXService()`. **TS-код полностью готов к использованию.**
- Если решим окончательно отказаться от backend FX — отдельный C-чекпоинт удаления (`functions/src/fx/` целиком + `FirestoreFXService.swift` + `FXSnapshotMapper.swift` Firebase-specific логика).

**Manual smoke (что нужно сделать тебе для проверки):**

1. На устройстве: убей Coffee swipe'ом из app-switcher'а (важно — UserDefaults cache не очистится, но `latestSnapshot()` re-trigger'ится на init `ChartsViewModel`).
2. Открой Coffee → Charts с Slovenia/Ljubljana фильтром (как на скрине из обсуждения C89). 
3. **Первый раз** ChartsViewModel сделает HTTP-call на `cdn.jsdelivr.net/...` — задержка ~50-300ms на первой загрузке (cold-cache). После этого 24h будет читать из UserDefaults без network.
4. **Ожидаемый результат:** `0,00 RUB Spent` превращается в реальную RUB-конверсию (для записи Latte 2€ при курсе ~82.5 RUB/EUR → ~165 RUB).
5. **Если RUB всё равно `—` или `0,00`:** значит fetch failed — проверь интернет на устройстве, либо открой Console.app → device logs → фильтр `subsystem: Coffee` `category: CurrencyAPIClient` или `RemoteFXService` → увидишь точный error.

**Closes** Phase 8.5 task #20 (RUB FX-conversion gap) **окончательно**, без зависимости от Blaze plan. **Снимает зависимость FX-pipeline от `firebase-storage-blaze-blocked` debt** — Storage всё ещё ждёт Blaze для аватаров (Phase 9), но FX больше не block'ируется.

---

**Previous update:** 2026-05-29 — closed **C89** (FX provider swap Frankfurter → `@fawazahmed0/currency-api`). Phase 8.5 task #20 — главный пользовательский pain-point: с C50 (Phase 3) и до сегодня в Charts/Calendar не было FX-конверсии RUB → USD/EUR (и обратно), потому что ECB через Frankfurter перестал публиковать RUB после марта 2022, и наш `/fx/{date}` snapshot физически не содержал ключ `RUB`. Юзеры с mixed-currency historical recorbs видели «—» в total spend, чарты теряли major chunk данных. **Триггер свапа** — manual smoke C87.7 показал, что и returning-user, и fresh-signup'у в Charts всегда показывалось «нет конверсии для RUB» даже после успешной авторизации, что превращало основную useful-feature чартов (cross-currency analytics) в no-op.

**Выбор провайдера** (research перед coding'ом, варианты были fix'ed на ask-stage'е):

- ❌ **`exchangerate.host`** (изначальный план) — теперь требует paid `access_key` (~$10/mo на Basic plan); free tier ограничен только USD-base'ом + 100 req/mo. Hard regression vs текущий free Frankfurter, не подходит.
- ❌ **`openexchangerates.org`** — free tier 1000 req/mo но USD-only base + register-required. Phase 10 если потребуется enterprise reliability.
- ❌ **CBR.ru** (Bank of Russia XML feed) — даёт точные RUB-rates от первого источника, но RU-specific и требует merge'ить с Frankfurter для не-RUB ставок (двойная сложность, два feed'а в Cloud Function).
- ✅ **`@fawazahmed0/currency-api`** (variant B, выбран user'ом) — **бесплатно, без API-key'а, daily-updated, любая base currency, включает RUB + 100+ других, hosted на jsDelivr CDN с Cloudflare Pages fallback'ом**. MIT-license, 4k stars, активно поддерживается с 2021. Ровно то, что нам нужно.

**Изменения:**

1. **Новый `functions/src/fx/currencyApi.ts`** (~280 LoC) — drop-in replacement для `frankfurter.ts`. Public API:
   - `parseCurrencyApiResponse(raw, base) → CurrencyApiResponse` — pure parser, шерит shape с legacy `FrankfurterLatestResponse` (`amount` / `base` / `date` / `rates`) что позволяет `snapshot.ts` не менять mapper-логику (только imports).
   - `fetchCurrencyApiLatest(base = "EUR")` — production fetcher с **dual-CDN failover**: jsDelivr primary → Cloudflare Pages fallback на любую network-class ошибку (DNS, TLS, non-2xx, timeout, abort). 10s per-attempt timeout (= 20s worst-case), оставляет headroom под Cloud Functions' 60s default + Firestore writes. Malformed-response errors (parse-fail) НЕ retry'ятся через fallback — same source feeds both endpoints, surface'ятся immediately.
   - `ACTIVE_FIAT_CURRENCIES` allowlist (~155 кодов) — вырезает крипту (BTC/ETH/ADA/...), драгметаллы (XAU/XAG/XPT/XPD), pre-EUR deprecated (DEM/FRF/ITL/...), revalued duplicates (BYR/MZM/SLL/VEB/...), Crown-dependency variants (GGP/IMP/JEP), HRK (заменён на EUR в 2023). Без allowlist Firestore-документ был бы ~30 KB вместо ~5 KB и BTC-rates могли бы случайно протечь в `Money.multiplied(by:)` на iOS.
   - `CurrencyApiError` с `kind: "network" | "malformed"` + `fieldPath` для structured error reporting.
   - **Base self-reference `eur:1` дропается** — iOS `FXSnapshot.rate(for:)` короткоciркуит'ит base case на single comparison против `base` field'а, так что хранить 1.0 redundantly бессмысленно.

2. **`snapshot.ts` — minimal-touch swap.** `FX_SOURCE_ID` сменён `"frankfurter.dev"` → `"currency-api"`. Import-type сменён `FrankfurterLatestResponse` → `CurrencyApiResponse`. Function signature `buildFXSnapshotDocument(response, fetchedAt)` визуально идентична — оба shape'а имеют те же 4 поля с теми же семантиками. Doc-comment обновлён (упомянул C89 swap + что историческе docs остаются valid с legacy attribution'ом). `formatRate` JSDoc-comment уточнён — провайдер даёт до 8 десятичных знаков (`1.16390450`) против Frankfurter'овых 5 (`1.0825`); precision intact, только формальная нотация (`Number.prototype.toString()` коллапсит trailing zeros uniformly).

3. **`refresh.ts` — provider rewire.** Imports + types swapped (`fetchCurrencyApiLatest` / `CurrencyApiError` / `CurrencyApiFetcher`). Schedule `0 16 * * *` UTC сохранён — currency-api публикует EOD-rates around 00:05 GMT, 16:00 UTC даёт CDN propagation buffer. Network-failure log message обновлён (`"frankfurter network failure"` → `"currency-api network failure"`).

4. **iOS-side cosmetic tweaks.** `FXServiceMock.fixture(...)` default `source: "frankfurter.dev"` → `"currency-api"` (mock-only, никаких behaviour-changes). Doc-comments в `FXSnapshot.swift` / `FXSnapshotMapper.swift` обновлены — упомянуты оба source-id (legacy + post-C89). **Test-data** в `FXSnapshotMapperTests` / `FXSnapshotTests` оставлен с literal `"frankfurter.dev"` — namely, эти тесты валидируют **round-trip** старых docs из Firestore (~April-May 2026 era, до C89), что и требуется как backwards-compat invariant.

**Удаления:** `functions/src/fx/frankfurter.ts` (~5.7 KB) + `functions/src/fx/frankfurter.test.ts` (~3.9 KB) удалены целиком, история в git'е.

**Tests:** Cloud Function suite — 4 suites / 42 tests passing (вырос с ~30 на ~12 новых тестов в `currencyApi.test.ts`: parser happy-path, allowlist filtering — крипта/металлы/deprecated/Crown-deps дропаются, base self-reference дроп'ается, rate-key uppercase'инг, USD-base forward-compat, malformed shapes/dates/rates/non-finite/empty-result, ACTIVE_FIAT_CURRENCIES whitelist contracts vs `CurrencyCatalog.popularCodes`). iOS-side FX suites (`FXSnapshotMapperTests` 13 + `FXSnapshotTests` 12 + `FXServiceMockTests` 7) — все 32 зелёные. `npm run lint` + `npm run build` clean.

**Manual smoke:** не требуется на этом C — pure backend infra change, для проверки нужно (1) deploy функции + (2) подождать до 16:00 UTC scheduled-run или manually trigger через `firebase functions:shell` + (3) проверить новый `/fx/2026-05-29` doc в Firestore Console содержит `RUB` ключ + `source: "currency-api"`. **Действие на стороне user'а:** `firebase deploy --only functions` (либо отложить до пакетного deploy'а с другими C). После deploy'а — open Charts с RU-recorbs / USD-recorbs → должна заработать FX-conversion вместо «—».

**Closes** Phase 8.5 task #20 (FX provider regression — RUB missing). Никакого нового debt'а — `frankfurter.dev` legacy snapshots в Firestore остаются valid (`source` field — informational, readers не filter'ят на нём; iOS `FXSnapshot.rate(for:)` работает с любым base/source).

---

**Previous update:** 2026-05-29 — closed **C87.7** (returning-user `ProfileSetup` flash fix). Manual smoke на C87.6 показал регрессию того же класса, что C87.3 закрыл для гостей: при tap'е «Sign in» на `EmailSignInView` с правильными credentials у уже-зарегистрированного email мелькал ~300-500мс экран «Давай знакомиться» (`ProfileSetupView`) перед transition на Home. Root cause тот же, что у guest-flash'а до C87.3: `AuthService` эмиттит `signedIn(user)` мгновенно, а Firestore `loadProfile(for:)` round-trip занимает 300-500мс — в этом окне `currentProfile` ещё `nil`, `RootDestination.resolve` для не-anonymous user'а возвращал `.profileSetup(user)`, SwiftUI рендерил wizard на 1-2 кадра, потом cascading update на `.main`. Anonymous-flow это не задевало, потому что C87.3 уже добавил `if user.isAnonymous { return .launching }` clause в `resolve` — нужно было обобщить тот же приём для **любого** signed-in user'а пока initial Firestore-fetch ещё в полёте. **Изменения:**

1. **`RootDestination.resolve` — новый параметр `isInitialProfileLoadInFlight: Bool = false`.** Default false для существующих unit-тестов и pure-resolve вызовов (никакой регрессии). При `signedIn(user)` + `profile == nil`: anonymous → `.launching` (как было), non-anonymous → `.launching` если флаг true (новое), иначе `.profileSetup(user)` (как было). Pure mapping остался pure — no I/O, no time, тестируется static-helpers.

2. **`AppRouter.isInitialProfileLoadInFlight` — приватный gate-флаг.** Set `true` в `observeProfile(for:)` при старте observation для нового userID; cleared `false` либо в `handleProfileUpdate` (первая успешная emission, вне зависимости профиль `nil` или set), либо в новом `markInitialProfileLoadResolved(for:)` (catch-ветка прямого `loadProfile`-throw'а — для flaky-network случаев когда initial load fail'ится но stream'инг будет работать), либо в `cancelProfileObservation` (sign-out reset). Pass'ится в `RootDestination.resolve` через `refreshDestination()`.

3. **Replaced `try?` на explicit `do/catch` в `observeProfile`'s priming load.** Раньше `loadProfile`-throw silently'но swallow'ился через `try?`, и stream-loop брал на себя. Теперь catch'аем явно и вызываем `markInitialProfileLoadResolved` чтобы router не остался стуком на `.launching` навсегда при network failure'е (graceful-degraded fallthrough → `.profileSetup` для legitimate new accounts; stream может позже emit'нуть профиль и переключить на `.main`).

**Edge cases (verified in tests):**
- **Returning email user** (seeded profile): start → `.launching` → `loadProfile` returns profile → `handleProfileUpdate(profile)` → flag cleared, profile set → `.main` directly. **Никакого `.profileSetup` flash'а.** Покрыто `test_firstResolution_returningUser_skipsProfileSetupFlash`.
- **Fresh signup** (no profile yet): start → `.launching` → `loadProfile` returns nil → `handleProfileUpdate(nil)` → flag cleared, profile still nil → fallthrough на `.profileSetup` (wizard appears immediately). Покрыто `test_firstResolution_freshSignup_routesToProfileSetup`.
- **Anonymous (guest)**: start → `.launching` → `loadProfile` returns nil → `handleProfileUpdate(nil)` → flag cleared, profile nil → anon-clause из C87.3 продолжает держать на `.launching` → `autoSeedAnonymousProfileIfNeeded` saves → `handleProfileUpdate(saved)` → `.main`. Никакого регресса C87.3. Покрыто existing `test_signedIn_anonymousNoProfile_staysOnLaunching` + `test_signedIn_anonymousWithProfile_routesToMain`.
- **Sign-out → sign-back-in same session**: `cancelProfileObservation` сбрасывает флаг; следующий sign-in arms gate заново. `test_signOut_returnsToAuthentication_andClearsProfile` — passes без изменений.
- **Pure resolve** (без AppRouter): default-arg сохраняет старое поведение. Все 11 существующих `RootDestinationTests` зелёные без правок.

**Tests:** `RootDestinationTests` (11 → 13, +`test_signedIn_noProfile_initialLoadInFlight_staysOnLaunching`, +`test_signedIn_noProfile_initialLoadComplete_routesToProfileSetup`) + `AppRouterTests` (9 → 11, +`test_firstResolution_returningUser_skipsProfileSetupFlash`, +`test_firstResolution_freshSignup_routesToProfileSetup`). Все 24 зелёные. Build green.

**Manual smoke:** sign-in с правильным email/паролем (returning user) → splash → main, **никакого flash'а ProfileSetup**. Sign-up свежим email (новый аккаунт) → splash → ProfileSetup wizard immediately. Guest tap → splash → main, как было после C87.3.

**Closes** ту же гонку profile-load → flash для всех signed-in user'ов, не только anonymous.

---

**Previous update:** 2026-05-29 — closed **C87.6** (Auth-flow polish bundle — 5 fixes из manual smoke на C87.5). После того как explicit two-button entry заработал EEP-immune, smoke раскрыл пять отдельных UX-defect'ов, которые я закрываю одним C-чекпоинтом потому что все они живут в auth-слое и шерят VM/state-инфраструктуру. **Изменения:**

1. **Banner-placement fix (#1).** В `EmailSignInView` и `EmailSignUpView` `InfoBanner` (top-level error) переехал ИЗ позиции «над formFields» В позицию «после forgot-password / formFields». Раньше любое появление/исчезновение banner'а ре-flow'ило весь form (поля скакали вниз/вверх на ~80pt) — типичный «pushdown layout» antipattern. Теперь banner `.transition(.opacity.combined(with: .move(edge: .top)))` появляется НИЖЕ полей, поля стоят на своих местах. `.animation(.easeOut(duration: 0.18), value: viewModel.topLevelError)` локализован на VStack — анимирует только banner-slot, не цепляет ScrollView geometry.

2. **Forgot-password — отдельный экран (#2 Variant C).** Раньше tap «Forgot password?» дёргал `viewModel.sendPasswordReset()` напрямую, который **переиспользовал** `isSubmitting` flag → loading-state включался на кнопке «Sign in» (на неправильной кнопке!), и success silently ничего не показывал — user думал что ничего не произошло. Решение:
   - **Новый `AuthRoute.passwordReset` case** в `AuthRoute.swift`.
   - **`AuthFlowViewModel.PasswordResetState`** — отдельная enum-машина `.idle / .sending / .sent(email)`, не пересекается с `isSubmitting`. `sendPasswordReset()` теперь валидирует email, идёт `.idle → .sending → .sent` (success) или `.sending → .idle + topLevelError` (failure). Метод `resetPasswordResetState()` сбрасывает машину в `.idle` (вызывается из `.onDisappear` view'а).
   - **Новый `Features/Auth/Presentation/PasswordResetView.swift`** (~170 LoC): single email-field (pre-filled из VM — если user перешёл с EmailSignInView, email сразу подставлен), pinned submit «Send reset link» с `isLoading: state == .sending`, в `.sent(email)` swap'ит email-field на success-card (96pt circle с checkmark на `Color.app.success.opacity(0.15)`, headline «Check your inbox» / «Загляни в почту», верификация email прописана verbatim в brand color, sub-caption «The link expires in 24 hours» / «Ссылка действует 24 часа», CTA «Done» → `dismiss()` → pop в EmailSignInView). Auto-focus email-field на `onAppear` через `Task.sleep(120ms)` mirror'я pattern из EmailSignIn/UpView.
   - **EmailSignInView.forgotPassword** теперь вызывает `navigate(.passwordReset)` (push, а не inline-action). `EmailSignInView` получил новый `init(viewModel:navigate:)` параметр; `AuthFlowView.destination(for:)` пробрасывает `path.append(_:)` через closure.

3. **Error-persistence fix (#3).** В `AuthEntryView`, `EmailSignInView`, `EmailSignUpView` на `onAppear` вызывается `viewModel.dismissTopLevelError()`. Раньше после failed-attempt'а на signIn → back на entry → re-push signIn пользователь видел тот же красный banner от прошлой попытки (because state'ом сидит на VM, а VM живёт между navigation'ами). На AuthEntryView добавлен `@State didAppearOnce` — на первый `onAppear` (app launch / sign-out → fresh entry) только error dismissed; на второй и далее (back-pop из downstream view'а) вызывается полный `clearAuthFormState()` — пользователь возвращается на чистый picker.

4. **Form-data persistence fix (#4).** Hybrid B+C из spec'а:
   - **B-часть:** `viewModel.clearAuthFormState()` — новый public-метод, wipe'ает email/password/passwordConfirmation + все field-errors + topLevelError + passwordResetState. Вызывается из `AuthEntryView.onAppear` начиная со второго прихода (см. п.3).
   - **C-часть:** `mode` setter на VM-уровне теперь не только `resetFormErrors()` (как было), но и `clearCredentials()` — приватный helper расширен чтобы стирать ТАКЖЕ email (раньше стирал только password + confirmation). Свич `signIn ↔ signUp` через mode-setter автоматически чистит всё. Раньше пользователь, набирая данные на signIn, нажимал back → back → signUp и видел те же email/password предзаполненные.
   - Net effect: попап entry-picker'а ВСЕГДА чистый; mode-toggle ВСЕГДА чистый. На самих form-screen'ах state сохраняется внутри одной push-сессии (если случайно прокручиваешь back и обратно за 2 секунды — данные не теряются, только если уходишь на entry).

5. **Apple/Google button label rename (#5).** В `Localizable.xcstrings` обновлены два существующих ключа (`auth.action.signInWithApple`, `auth.action.signInWithGoogle`) — values изменены с «Continue with Apple/Google» / «Продолжить с Apple/Google» на **«Sign in with Apple/Google»** / **«Войти с Apple/Google»**. Compliance-check: «Sign in with Apple» — это официальный product-name из Apple HIG (литерально требуется этой формулировкой для App Review), «Sign in with Google» — стандартный label в Google Identity Services brand guidelines. Comment'ы в xcstrings явно ссылаются на HIG/brand guidelines. Id'и кнопок (`auth.entry.apple`, `auth.entry.google`) и accessibility labels не трогали — VoiceOver читает обновлённый `titleKey` напрямую. «Sign in» / «Войти» (email-form CTA, `auth.action.signIn`) уже был корректен с C87.5, не трогали.

**Новые keys:** `auth.action.done`, `auth.action.passwordReset.send`, `auth.passwordReset.title`, `auth.passwordReset.subtitle`, `auth.passwordReset.sent.title`, `auth.passwordReset.sent.subtitle` — все RU/EN, manual extraction state, comment'ы привязаны к C87.6 чтобы будущему translator'у был контекст.

**Tests:** `AuthFlowViewModelTests` расширен с 11 до 18 тестов — новые: `test_modeChange_clearsCredentials` (#4 verification), `test_clearAuthFormState_wipesEverything` (#4), `test_sendPasswordReset_invalidEmail_setsFieldErrorAndStaysIdle` (#2), `test_sendPasswordReset_success_transitionsToSentWithEmail` (#2), `test_sendPasswordReset_failure_revertsToIdleAndSetsTopLevelError` (#2), `test_resetPasswordResetState_clearsSent` (#2 lifecycle), `test_sendPasswordReset_doesNotTouchIsSubmitting` (#2 — explicit assertion что isSubmitting === false до/после, ловит регрессию при случайном reuse флага). Все 18 проходят за <0.3s.

**Manual smoke:** (a) AuthEntry — pop из signIn возвращает чистый picker без банера и без email/password; (b) signIn → enter wrong password → red banner появляется СНИЗУ полей, поля не двигаются; (c) tap «Forgot password?» → push на новый screen с pre-filled email; (d) on send → button показывает spinner, sign-in submit на предыдущем screen НЕ trigger'ится; (e) success → swap на «Check your inbox» card с email пользователя; (f) tap «Done» → pop на signIn; (g) tap Apple-кнопку — label теперь «Sign in with Apple» (RU «Войти с Apple»); (h) набираем email на signIn → back → signUp — поля чистые; (i) banner на signUp («email already registered») появляется НИЖЕ полей.

**Closes** все 5 пунктов из C87.5 manual-smoke. Никакой новый debt не появился.

---

**Previous update:** 2026-05-29 — closed **C87.5** (AuthEntry: explicit two-button entry + pinned submit + email auto-focus, EEP-immune). Manual smoke выявил: tap «Войти / Создать» (slash-form CTA из C87.2) с уже-зарегистрированным email пробрасывал на «Создать аккаунт» вместо «Войти», далее на submit'е выпадал red banner «Email уже зарегистрирован». Root cause — Firebase **Email Enumeration Protection** (default-on для проектов после Sept 2024): `auth.fetchSignInMethods(forEmail:)` всегда возвращает empty array независимо от registration state, что превращало `emailExists` в always-false → `EmailLookupView` → всегда `.signUp` → server-side rejection. Я этот caveat фиксировал в C87.1 phase-status'е как «graceful-recovery hop в Phase 9», но manual UX оказался unacceptable. Также `fetchSignInMethods` Firebase отметил deprecated в [migration guide](https://firebase.google.com/docs/auth/web/email-enumeration-protection) — probe-then-route паттерн на уровне SDK мёртв. Решение: убрать probe целиком, заменить на explicit two-button entry. **Изменения:**

1. **AuthEntryView — две email-кнопки.** Primary `emailCTA` теперь `Sign in with Email` / `Войти с Email` (filled brand) → `navigate(.signIn)` напрямую. Новый `signUpCTA` ниже OR-divider'а перед guest-link'ом — `Sign up` / `Создать аккаунт` (secondary outline, `surfaceRaised` bg + `brandPrimary` border + `brandPrimary` foreground для consistent leading-icon shape) → `navigate(.signUp)`. Equal-weight CTA на обоих эндах divider'а: «реальный аккаунт» путь (sign-in primary + sign-up secondary outline) над «без аккаунта» (guest text-link). Sign-up styled secondary outline (НЕ primary) чтобы не конкурировать визуально с sign-in primary — двух одинаковых brand-filled CTA на одном экране быть не должно.
2. **Полное удаление email-lookup инфраструктуры.** Удалён `Features/Auth/Presentation/EmailLookupView.swift` (3734 байта). Удалён `AuthRoute.emailLookup` case (history-note комментарий описывает зачем удалили — для будущих maintainer'ов). Удалён `AuthService.emailExists(_:)` из protocol + `FirebaseAuthService` impl + `AuthServiceMock` Method case `emailExists` + `registeredEmails` storage + `seedRegisteredEmails(_:)` test hook. Удалён `AuthFlowViewModel.lookupEmail()` + `isLookingUpEmail` published property. Удалена destination-логика `case .emailLookup` из `AuthFlowView` + path-rewrite hack (`if path.last == .emailLookup { path.removeLast() }`). EEP-immune by construction — больше нет probe-кода вообще.
3. **EmailSignInView + EmailSignUpView — pinned submit + auto-focus email.** Submit-button (`auth.action.signIn` / `auth.action.signUp`) перенесён из ScrollView'а в `safeAreaInset(edge: .bottom)` — pinned внизу экрана с `Color.app.background` подложкой; iOS автоматически поднимает над клавиатурой, не требует ScrollViewReader workaround'ов. На `onAppear` запускается `Task { Task.sleep(.milliseconds(120)); focusedField = .email }` — 120ms delay даёт push-анимации устаканиться перед клавиатурой (без него iOS occasionally дроupает первый focus event на freshly pushed view). User вошёл → клавиатура ready → email-field active → одно меньше тапов до save'а.
4. **L10n cleanup.** Переименован `auth.action.continueWithEmail` → `auth.action.signInWithEmail` («Sign in with Email» / «Войти с Email») + `.a11y` companion. Добавлен `auth.action.signUpWithEmail` («Sign up» / «Создать аккаунт») + `.a11y`. Удалены неиспользуемые ключи: `auth.action.continueWithEmail` (старый), `auth.action.continueWithEmail.a11y` (старый), `auth.action.continue` (был только на EmailLookupView), `auth.emailLookup.title`, `auth.emailLookup.subtitle`. Existing subtitle копии для signIn/signUp оставлены as-is — обе уже coffee-toned (signIn: «Войди, чтобы продолжить с того места, где остановился», signUp: «Начни кофейный дневник за минуту»).

**Tests:** `AuthFlowViewModelTests` (11 тестов) + `RootDestinationTests` (11 тестов, включая anon-cases из C87.3) + `AppRouterTests` + `LegalCopyTests` (5 тестов) — все зелёные. Существующие тесты не использовали `lookupEmail` / `emailExists` / `registeredEmails` (планировалось добавить в Phase 9 spec session) — никакого test-rewriting.

**Manual smoke:** (a) AuthEntryView — две email-кнопки, primary brand-filled (sign-in) над OR-divider'ом, secondary outline (sign-up) под; (b) tap «Войти с Email» → push'ит EmailSignInView, клавиатура ready, email-field auto-focus, submit pinned внизу; (c) tap «Создать аккаунт» → push'ит EmailSignUpView, аналогично; (d) на signIn вводим существующий email + правильный пароль → success; неправильный пароль → `Введенный Email или пароль некорректны`; (e) на signUp существующий email → `Этот email уже зарегистрирован` banner (server-side, без false-negative routing); (f) Back возвращает на entry picker; (g) toggle keyboard на любом из forms — pinned submit плавно поднимается над клавиатурой, не overlap'ит content.

**Closes** двойной долг: (1) старый C87.1 EEP caveat note (был как «graceful-recovery hop в Phase 9», теперь не нужен — root-cause устранён), (2) обновляет `guest-upgrade-link-account-ui` debt — `linkEmail` + `link(with:)` остаются в service-слое для будущей UI-имплементации, но `emailExists` больше не упоминается там как «service-готов» (он был в той же категории, но тоже EEP-deprecated; для linking flow используется catch-`credentialAlreadyInUse` паттерн, не probe).

---

**Previous update:** 2026-05-29 — closed **C87.4** (legal-copy unification — clickable Terms/Privacy links на AuthEntry + ProfileStepConsent через shared `LegalCopy` helper). Apple App Store Review требует чтобы в момент implicit consent (любое sign-in / guest tap) пользователь мог сразу открыть Terms/Privacy документы — недоступный legal-текст технически нарушает информированное согласие (GDPR + iOS HIG). Раньше `auth.entry.legal` рендерился как plain `Text(LocalizedStringKey)` без ссылок, а `profile.consent.text` имел inline markdown но с **захардкоженным** `coffee-app.example.com/...`, в то время как `AppLinks.swift` уже декларировал `example.com/coffee/...` — два разных placeholder'а, потенциальный drift. Решение: новый `LegalCopy` helper (`Features/Settings/Domain/LegalCopy.swift`, ~80 LoC) с двумя API: `attributedString(forKey:terms:privacy:)` (lookup по xcstrings key через `NSLocalizedString` + дефолты на `AppLinks.termsOfService` / `AppLinks.privacyPolicy`) и pure-template overload для тестов. Под капотом: `String(format: template, terms.absoluteString, privacy.absoluteString)` подставляет URL'ы в positional `%1$@` / `%2$@` плейсхолдеры markdown-template'а, потом `AttributedString(markdown:options:.inlineOnlyPreservingWhitespace)` парсит в attributed string. Failure mode: если markdown сломан (translator typo) — fallback на plain `AttributedString(formatted)` без ссылок, view не падает. Обновлены оба ключа в `Localizable.xcstrings` на единый формат `[label](%1$@) … [label](%2$@)` с positional URL placeholders (Terms всегда первый, Privacy второй — translator-contract зафиксирован в comment поле); `auth.entry.legal` + `profile.consent.text` теперь читают из одного source of truth (`AppLinks`), Phase 10 swap placeholders → real URLs остаётся one-edit-one-file. Tests: новый `CoffeeTests/LegalCopyTests.swift` (5 тестов: positional URL substitution + markdown labels preservation + broken-markdown graceful fallback + bundle-lookup для обоих ключей валидирует AppLinks-URLs landing'и). Build + 11 тестов LegalCopy/AppLinks suites зелёные. **Closes** `auth-entry-legal-clickable-links` debt.

---

**Previous update:** 2026-05-29 — closed **C87.3** (AuthEntryView Variant J — final icon-alignment + divider polish + guest-flash fix). User-фидбек на C87.2 раскрыл четыре пункта: иконки трёх кнопок были на разных X-coord'ах (HStack-центрирование + три разных label-длины + `.imageScale(.medium)` в `AppButton` против fixed 22pt в `SocialAuthButton`); 24pt gap между email и Apple visual'но недостаточен; OR-divider убран в C87.2 целиком, но между OAuth-кластером и guest-link'ом нужен явный визуальный разрыв; «Try without account» вызывал ~300ms flash экрана `ProfileSetupView` перед переходом на Home. User отдельно подтвердил: цвета Apple/Google buttons остаются как есть (Apple HIG + Google brand guidelines регламентируют конкретные палитры — unifying = App Review risk).

**Решение:**

1. **Новый `AuthProviderButton<Icon: View>` компонент** (`Features/Auth/Presentation/Components/AuthProviderButton.swift`). Leaf-уровень для трёх auth-entry buttons: leading-aligned layout, fixed 28pt icon slot (один и тот же X-coord для email envelope, Apple logo, Google G), min-height 56pt, `Spacer(minLength: 0)` после Text — label прижат к иконке, не центрируется. Конфиг через init: `foreground` / `background` / `borderColor` / `borderWidth` / loading flag (показывает ProgressView в том же icon-slot'е) / опциональный `accessibilityLabelKey` (для email — spelled-out alternative «Sign in or sign up with email», иначе VoiceOver читает slash литерально). Generic over `Icon: View` — каждая кнопка передаёт свой leading-icon ViewBuilder'ом (Apple SF asset, Google multicolor G через LinearGradient, email SF envelope). Per-provider press style + `disabled(isLoading)` + `.opacity` под `isEnabled` — единый interaction feel. **Удалён** `SocialAuthButton.swift` (4915 байт) — единственный consumer был AuthEntryView, теперь покрыт новым компонентом.
2. **Gap email → OAuth-стек = 40pt.** Email CTA получил `.padding(.bottom, AppSpacing.md)` поверх существующего `VStack(spacing: AppSpacing.xl) = 24` → итого 24+16 = 40pt вертикального разрыва. Email теперь визуально «отдельный primary CTA», Apple+Google ниже читаются как «alternative providers». Регулировка — в `AuthEntryView.body`, line с `emailCTA.padding(.top, AppSpacing.md).padding(.bottom, AppSpacing.md)`.
3. **OR-divider возвращён** перед guest-link'ом (но БЕЗ caption «without an account» из C87 — теперь caption не нужен, потому что под divider'ом остался только guest, его роль очевидна без explanatory копии). Восстановлен ключ `auth.entry.divider` в `Localizable.xcstrings` (EN: «or» / RU: «или», uppercased через `.textCase(.uppercase)`). HStack: `dividerLine` + Text + `dividerLine`, `Rectangle().fill(Color.app.borderSubtle).frame(height: 1)`. Удалённый в C87.2 ключ `auth.entry.divider.subtitle` НЕ возвращался — caption больше не нужен.
4. **Guest-flash fix через `RootDestination.resolve(...)`.** Root cause: при tap'е на «Try without an account» Firebase эмиттит `signedIn(anonUser)` мгновенно, но `UserProfile` saving (`AppRouter.autoSeedAnonymousProfileIfNeeded` → `profileService.saveProfile(anonymousDefault)`) занимает 300-500ms; в этом окне `profile == nil` + `signedIn(user)` → `RootDestination.resolve` возвращал `.profileSetup(user)`, и SwiftUI рендерил ProfileSetupView pp один frame перед тем как cascading update сменял destination на `.main`. Fix: в `case .signedIn(let user)` для `user.isAnonymous == true` && `profile == nil` теперь возвращается `.launching` (splash остаётся виден до тех пор, пока auto-seed не вернёт сохранённый profile, после чего `handleProfileUpdate(saved)` пересчитывает destination → `.main`). Не-anonymous flow без изменений: regular email/Apple/Google sign-up по-прежнему идёт `.profileSetup(user)` → 3-step wizard'у. Test coverage: новые `test_signedIn_anonymousNoProfile_staysOnLaunching` + `test_signedIn_anonymousWithProfile_routesToMain` в `RootDestinationTests`.

**L10n:** +1 ключ (`auth.entry.divider`, RU/EN, manual extraction state).

**Tests:** `RootDestinationTests` + `AppRouterTests` зелёные (включая два новых anon-test'а). Build green.

**Manual smoke:** (a) AuthEntryView — три иконки на одной X-линии, 28pt slot; gap email↔Apple визуально читается как «отдельный primary CTA»; OR-divider перед guest text-link'ом; (b) tap Apple/Google → ProgressView появляется в icon-slot'е (replaces glyph, не добавляется к нему); (c) tap «Try without an account» → splash visible до Home, **никакого flash'а ProfileSetup** — сразу Home + newcomer celebration; (d) toggle Dark mode → Apple bg flips white→black и обратно (HIG-compliant), Google остаётся на surfaceRaised; (e) error banner появляется в slot'е выше divider'а — кнопки не реflow'ят.

**Closes in Phase 8.5:**

- **C89.5** ✅ — описание выше (FX pivot Cloud-Function → client-side fetch; closes Phase 8.5 task #20 окончательно, снимает FX-зависимость от Blaze plan).
- **C89** ✅ — описание выше (FX provider swap Frankfurter → `@fawazahmed0/currency-api`; код merged + tested, но НЕ задеплоен — заменён client-side подходом в C89.5).
- **C87.7** ✅ — описание выше (returning-user ProfileSetup flash fix — обобщение C87.3 anon-clause на все signed-in user'ы через `isInitialProfileLoadInFlight` gate).
- **C87.6** ✅ — описание выше (5 fixes из C87.5 manual-smoke: banner placement, dedicated PasswordResetView, error/form-data persistence, Apple/Google rename).
- **C87.5** ✅ — описание выше (explicit two-button email entry + pinned submit + EEP-immune).
- **C87.4** ✅ — описание выше (legal-copy unification + clickable links).
- **C87.3** ✅ — описание выше.
- **C87.2** ✅ — AuthEntryView Variant J restructure (top of C87.1, ещё одна manual-smoke итерация). Final layout: **hero (title + переписанный coffee-tone subtitle)** → **primary email-aware CTA** «Войти / Создать» с email-иконкой + spelled-out a11y label «Войти или создать аккаунт по email» (slash в визуальной форме, читается естественно для sighted; VoiceOver получает full sentence чтобы не произносить slash литерально) → **24pt gap (без OR-line + без caption)** → **Apple + Google OAuth-стек** → **guest text-link** «Попробовать без аккаунта» (plain Button без капсулы, в `textSecondary`, минимальный визуальный вес — exit ramp вместо CTA) → **error slot** (zero-height когда чисто, `InfoBanner` с opacity+scale-transition при появлении, `ScrollViewReader.scrollTo(anchor: .bottom)` авто-фокусирует banner на small screens) → **legal disclaimer pinned bottom** через `.safeAreaInset(edge: .bottom)` (всегда виден, не уезжает за пределы viewport'а при scroll'е, кнопки не скачут при появлении ошибки). Hero subtitle copy: «Sign in or create an account — keep your coffee story with you.» / «Войти или создать аккаунт — кофейная история всегда с тобой.» — выкинул вводящее в заблуждение «sync across devices» (у нас iPhone-only в v1, нет iPad/macOS), добавил мягкую coffee-метафору без overpromise. Удалены keys `auth.entry.divider` + `auth.entry.divider.subtitle` (OR-разделитель ушёл целиком). `auth.action.continueAsGuest` переписан с «Continue as guest» на «Try without an account» / «Попробовать без аккаунта» — точнее отражает trade-off (нет аккаунта → данные локальные → создай позже). Ленivый indicator (.small ProgressView рядом с label'ом) на guest-link'е и `disabled(activeProviderSubmission != nil)` чтобы тап нельзя было дублировать пока в полёте. Build green.

  **User-spec развилки** (зафиксированы перед coding'ом через AskMode):
  - Hero subtitle → coffee-метафора (RU A / EN A), не минимум.
  - Email button label → slash-форма «Sign in / Sign up» / «Войти / Создать» + spelled-out a11y.
  - Email button hierarchy → `.primary` (filled brand), Apple/Google остаются secondary `SocialAuthButton` — email теперь явно главный CTA.
  - Apple/Google разделитель → просто 24pt gap, без divider line / caption.
  - Guest visual style → `textSecondary` без подчёркивания (минимальный вес).
  - Error placement → safe-area-inset с auto-scroll (для iPhone SE / mini где banner может уехать за viewport).

- **C87.1** ✅ — AuthEntryView Variant D polish (раскрыто после C88, manual-smoke выявил semantic mismatch). User поднял 4 несостыковки: (a) capshn «без аккаунта» под OR покрывал и guest, и «Already have an account? Sign in» link — последний по факту ОБ аккаунте, (b) «Continue with Email» вёл на `Create your account` хотя префикс «Continue» намекает на existing account, (c) логика разделения на «с/без аккаунта» через OR была декларативной, но не прорисованной в реальном размещении кнопок, (d) Sign-in link и guest button лежали в одной секции без объединяющего смысла. Решение — Apple-style email-aware routing: новый `AuthService.emailExists(_:)` (Firebase implementation через `auth.fetchSignInMethods(forEmail:)`, mock через seeded `registeredEmails: Set<String>`), новый `AuthRoute.emailLookup`, новый `EmailLookupView` (single email field + Continue button → `viewModel.lookupEmail()` → backend probe → push `.signIn` если email known или `.signUp` если нет, при этом lookup убирается из path'а чтобы Back возвращался на entry picker, а не на transient lookup screen). На AuthEntryView: `Continue with Email` теперь идёт в `.emailLookup` (label сохранён, теперь семантически точен — приложение само разберётся sign-in vs sign-up); HStack «Already have an account? Sign in» удалён целиком (его роль перенята email-aware lookup'ом); под divider'ом остался только guest, capshn «без аккаунта» теперь правдив. EEP caveat задокументирован: с Email Enumeration Protection в Console (default для проектов после Sept 2024) `fetchSignInMethods` всегда возвращает empty, в этом случае user попадёт на signUp form, и при server-rejection `emailAlreadyInUse` существующий error banner ловит ошибку (поправка graceful-recovery hop'а в Phase 9 release-prep). L10n: +3 ключа (`auth.emailLookup.title` / `auth.emailLookup.subtitle` / `auth.action.continue`), `auth.action.alreadyHaveAccount` возвращён в full-sentence форму («Already have an account? Sign in» / «Уже есть аккаунт? Войти») — теперь его использует только WelcomeView как полностраничный clickable label, дубль verb'а на AuthEntry больше не возможен потому что link убран. Tests: `AuthFlowViewModelTests` зелёные (старые сценарии не регрессировали; `lookupEmail` test coverage — отдельная задача после Phase 9 spec'а на test scope).
- **C88** ✅ — Anonymous-flow refactor (#10). Гость нажимает «Continue as guest» → Firebase возвращает `signedIn(user)` с `user.isAnonymous == true` → `AppRouter.handleProfileUpdate(nil, …)` теперь видит anon-флаг и через одноразовый guarded `Task` сохраняет `UserProfile.anonymousDefault(...)` (новый locale-driven factory: country → `CountryCatalog.autoDetect()`, currency → `CurrencyCatalog.currency(forCountry:)` с US/USD fallback'ом, `firstName: "Guest"`, `privacyAcceptedAt = now` — implicit consent тапом на guest-кнопку рядом с legal-текстом). Save fail → `autoProfileSeedAttempts.remove(userID)` для retry на следующем emission'е, success → cascading `handleProfileUpdate(saved)` → `RootDestination.resolve` → `.main(user, profile)` без захода в 3-step wizard. На sign-out `cancelProfileObservation()` чистит set, чтобы повторный sign-in сработал заново. ProfileSetupView top bar: на первом step (`isOnFirstStep`) back-button заменён на прозрачный 44pt-placeholder — disabled-greyed icon семантически бесполезен (некуда возвращаться внутри wizard'а), placeholder сохраняет geometry progress-dots'а. Tests: `AppRouterTests` + `RootDestinationTests` зелёные. **Closes debt** `welcome-anonymous-mode`. Note: фактическая кнопка «Continue as guest» работает только если в Firebase Console включён Anonymous Authentication provider — это deployment-side setting, в коде уже учтено (`AuthServiceMock.signInAnonymously()` тестируется отдельно).
- **C87** ✅ — Auth UI patches. (#11) `auth.action.alreadyHaveAccount` теперь без verb («Already have an account?» / «Уже есть аккаунт?»), Sign in рендерится отдельной Button рядом — закрыло duplicate «Войти Войти». (#12) Под OR divider'ом добавлен subtitle caption «without an account» / «без аккаунта» — disambiguates secondary actions block (guest path) от sign-in link'а ниже. (#13) Новый `AppTextField.Kind.newPassword` с `UITextContentType.newPassword`; sign-up password + confirmation fields переключены на него — iOS теперь предлагает Keychain-generated strong password вместо empty fill-from-saved sheet'а. (#14) `PasswordValidator.minimumLength` снижен с 8 до 6 (Firebase hard-floor), letter/digit checks убраны из `validate(_:)` — переехали в `strength(_:)` как scoring inputs. Новый `AuthFlowViewModel.shouldShowWeakPasswordWarning` (mode == signUp && validate.isValid && strength == .weak) драйвит inline yellow warning под strength meter'ом, submit button enabled на любой password >= 6 chars. (#16) `ProfileStepConsent.consentRow` HStack alignment `.firstTextBaseline` → `.top`, checkbox получил fixed 22×22 frame на ZStack-уровне + 2pt top padding для cap-height anchor — root cause: checkmark Image появлялся внутри ZStack и менял firstTextBaseline → текст реflow'ил на ~1pt. Tests: `ValidationTests.PasswordValidatorTests` обновлены — `test_missingLetter_*` / `test_missingDigit_*` заменены на `test_digitsOnlyAtLeastSix_isValid` / `test_lettersOnlyAtLeastSix_isValid` (теперь passes); strength_scales preserved (новая scoring formula выдаёт идентичные tier'ы для всех существующих fixtures).

---

**Previous update:** 2026-05-25 — closed **C86** (Phase 8 polish + manual smoke + wrap-up). Phase 8 закрыта целиком. Три направления:

1. **A1 — sticky-celebrated state в `AchievementDetailSheet`.** User-facing UX-противоречие: `newcomer` rule transient by design (фаер'ит пока profile в 30-day window, потом `progress.isUnlocked` → `false`), но C85 celebration уже показан и в store его ID есть. На день 31 tap по badge'у — locked-branch с 0/1 progress ring'ом, как будто achievement никогда не был получен. Fix: `HomeViewModel.celebratedIDs` теперь `public private(set)`, `AchievementDetailSheet` принимает новый `wasCelebrated: Bool = false`, computed `private var isEarned: Bool { progress.isUnlocked || wasCelebrated }` подставлен везде где hero/bodyZone бранчевались на `progress.isUnlocked`. Strip и `AchievementGridTile` остаются на raw `progress.isUnlocked` — newcomer естественно сваливается со strip как «starter cue, outgrown», что и заложено в spec'е. HomeView call-site: synthesizes parameter-less `Achievement(id: id, parameter: nil)` для `AchievementDetailStats.stat(...)` lookup'а когда badge заrun'ил из live `viewModel.achievements` set'а — это даёт newcomer'у его «Joined N days ago» stat capsule в sticky-earned state'е. Default `wasCelebrated: false` сохраняет previews/заглушки на legacy behaviour без принудительного `UnlockEventStore` threading'а.
2. **B — single GeometryReader в `UnlockCelebrationView.sparkleLayer`.** Раньше каждая из 14 sparkle/dot частиц wrapped'илась в свой `GeometryReader` → 14 nested layout-passes тикали каждый animation frame (60 Hz). Свёл в один `GeometryReader` на root layer, `TimelineView` внутри, particles используют capt'ed `geo.size` через signature `sparkleParticle(_:elapsed:in:)`. Функционально identical, заметно дешевле на layout system'е. Visual diff'а нет.
3. **C — multi-unlock burst test.** Новый `test_celebrationQueue_multiUnlockBurstFollowsCatalogOrder` в `HomeViewModelTests`: 4-record seed в 4 distinct drinks × 2 distinct countries (один shy от experimenter и traveller thresholds), bootstrap силлентится (0 unlock'ов), потом `repo.create(...)` одного record'а с 5-м distinct drink'ом + 3-м distinct country (mocha в FR) — оба rule'а fire'ят на одном recompute. Assert: queue → `[.experimenter, .traveller]` (catalog declaration order, не set / insertion), store persist'ит оба ID на той же recompute pass. Полностью покрывает diff arm для concurrent unlock'ов.

**Manual smoke** (рекомендуется для финального confidence перед закрытием Phase 8): (a) **VoiceOver** — celebration overlay читает headline + title + brand-voice + announces CTA; detail sheet locked branch announces «X of Y» count; (b) **landscape rotation** — celebration ZStack центрируется, particles адаптируются к новому viewport через single GeometryReader; (c) **Dynamic Type Large/XL** — celebration title (`largeTitle.rounded.bold`) + brand-voice (`title3.rounded.regular`) умещаются без trunc'а, detail sheet hint copy в `progressCard` тянется на 2-3 строки без overflow'а; (d) **fresh install + sign in с прод-historу** — silent bootstrap, никаких burst'ов; (e) **новая регистрация** — newcomer celebration появляется через 1-2 сек после Home open; (f) **31 день после регистрации** — sticky-celebrated newcomer detail sheet всё ещё показывает earned hero (golden gradient + medal pill), но newcomer пропадает со strip (transient by design).

**Wrap-up:** Phase 8 закрыта. C81–C86 + polish ✅. Next active phase — **Phase 9** (Notifications / Shortcuts / Siri).

---

**Previous update:** 2026-05-25 — closed **C85** (UnlockEventStore + diff-detection + UnlockCelebrationView overlay). Четыре направления:

1. **`UnlockEventStore` protocol + 2 impl'а** (`Features/Achievements/Domain/UnlockEventStore.swift`). Persistence boundary для celebration memory: `loadCelebratedIDs(for:)` / `markCelebrated(_:for:)` с per-user keys (`achievements.unlocked.<userID>`). `UserDefaultsUnlockEventStore` (`final class … @unchecked Sendable`, mirrors codebase pattern для UD-backed services) — round-trip через sorted `[String]` (UserDefaults не persist'ит `Set` нативно; sorted на write для deterministic on-disk shape, useful в debug). `InMemoryUnlockEventStore` (`@unchecked Sendable` final class с DispatchQueue) — для tests + previews + ServiceContainer.preview(). Wired в `ServiceContainer` (production = `UserDefaultsUnlockEventStore()`). Per-user keys (вместо одного dict) — sign-out drop = просто remove одного UD key, без race-y mutations.
2. **Diff-detection state machine в `HomeViewModel.recompute()`.** Public API: `var celebrationQueue: [Achievement]` + `func dismissCurrentCelebration()`. Private state: `celebratedIDs: Set<String>` (mirror стора) + `didBootstrapCelebrations: Bool` + **`hasObservedRecords: Bool`** (gate, см. ниже) + `static let bootstrapSilentThreshold = 2`. Машина в `recompute()`: pure recompute (stats/achievements/progresses/insights) НЕ зависит от celebration arm; celebration arm запускается ТОЛЬКО если `hasObservedRecords` (latch'ится в `apply(records:)`). Это ключевой фикс — без него `loadFXSnapshot(isInitial: true)` triggers `recompute()` ДО первого records-emission, пустой `records` evaluator'ом → `currentUnlocked = {newcomer}` (rule on profile age alone) → bootstrap arm latches `didBootstrapCelebrations = true` против wrong снепшота → реальные unlock'и потом маскируются. Под gate'ом два arm'а: **Bootstrap** (first recompute с records) — diff `currentUnlocked - celebratedIDs`; если `count >= 2` → silent (cross-device replay heuristic, brand-new user не может realistically unlock 2+ за один раз — drinkLover нужен 20 records, traveller 3 country, etc.); если 0 / 1 → queue (preserves brand-new user newcomer celebration). **Diff** (subsequent recomputes) — newly unlocked → queue в catalog declaration order. Preservation: и newly-queued IDs, и silently-bootstrapped persist'ятся в store в той же recompute pass — re-emission того же records snapshot не re-queue'нет.
3. **`UnlockCelebrationView` overlay** (`Features/Achievements/Presentation/UnlockCelebrationView.swift`, ~370 LoC). Full-bleed `LinearGradient(brandPrimary → brandSecondary)` + 14 deterministic SF particles (`sparkle` в `brandAccent` + `circle.fill` в white, xorshift32 seed по `id.rawValue.hashValue`) drift'ящих upward через `TimelineView(.animation)` с per-particle phase для sustained twinkle (не single pulse). Hero: 140pt gold `brandAccent` medal disc + 200pt blurred halo + symbol в `textOnBrand` (тот же recipe что unlocked branch в `AchievementDetailSheet`, scaled up). Foreground stack: uppercase tracked headline («Achievement Unlocked!» / «Достижение открыто!»), `largeTitle.rounded.bold` achievement title, `title3.rounded.regular` brand-voice line (через те же `achievement.X.sheet.description` ключи что и detail sheet — code factored as parallel switches на purpose, чтобы новый `AchievementID` ловился compile-error'ом в обоих местах). CTA: full-width capsule в `textOnBrand` с label «Nice!» / «Здорово!» в `brandPrimary`. Поведение: spring(0.55, 0.6) entry на medal scale 0 → 1.1 → 1.0, easeOut delay'ed fade-in для headline / title / CTA, **`.heavy` impact + `.success` notification haptic** на appear, auto-dismiss через `task(id: achievement.id) { Task.sleep(.seconds(4)); onDismiss() }` (cancellation auto на view removal). VoiceOver: `accessibilityAddTraits(.isModal)` на root + a11yLabel/Hint на content stack.
4. **Render hook в `MainAuthenticatedShell`.** `.overlay { if let head = vms.homeVM.celebrationQueue.first { UnlockCelebrationView(achievement: head, onDismiss: { vms.homeVM.dismissCurrentCelebration() }).id(head.id).transition(...) } }` + `.animation(.easeInOut(duration: 0.3), value: vms.homeVM.celebrationQueue.first?.id)`. `.id(head.id)` — guarantees fresh `@State` storage между queued elements (entry spring + sparkle TimelineView reset cleanly back-to-back). Render level — shell, не MainTabView; sheets из MainTabView (AddRecord etc.) cover overlay визуально до dismiss, потом overlay появляется. Это match'ит Apple Fitness pattern: award celebration после workout summary close, не поверх. Multi-unlock queue: dismiss removes head → SwiftUI диффит → next `.id` rebuilds → next celebration анимируется.

**L10n:** +5 ключей (`celebration.headline`, `celebration.cta`, `celebration.a11yLabel`, `celebration.a11yHint`) — RU/EN, manual extraction state.

**Tests:** новый `CoffeeTests/UnlockEventStoreTests.swift` (12 тестов: load/mark/union/per-user-isolation/idempotent/empty-no-op/seed/reset для InMemory + scoped UserDefaults suite для UD impl + persisted-shape-is-sorted-array + storageKey-anonymous-fallback). +4 теста в `HomeViewModelTests`: `crossDeviceBurstIsSilentlyBootstrapped` (5 distinct drinks + newcomer profile → {newcomer, experimenter} ≥ threshold → silent), `brandNewUserGetsNewcomerCelebration` (empty records, newcomer profile → first emission queues newcomer), `storeBackedIDsAreNotReQueued` (pre-seed store with newcomer.rawValue → diff sees no new IDs), `dismissAdvancesAndIsIdempotent`. Sibling helper `makeViewModelWithStore(...)` (4-tuple return) рядом с легаси 3-tuple `makeViewModel(...)` — не ломает 22 call site'а stat-фокусных тестов. Build + tests green.

**User-spec развилки** (закреплено через `AskQuestion` перед coding):
- CTA copy → «Nice!» / «Здорово!» (warm coffee tone, не Apple-default «Awesome»).
- Confetti → SF Symbols only (sparkle + circle.fill в brand-палитре). Без emoji 🫘☕ (Apple-polish > literalism, и SF не имеет coffee bean glyph'а).
- Render level → overlay на MainAuthenticatedShell (под presented sheets — celebration появится после dismiss модалки).
- Headline → «Achievement Unlocked!» / «Достижение открыто!» (классика, supporting label под title-герой).

**Manual smoke** (рекомендуется на real device): (a) вайп Coffee из iOS Settings → reinstall → sign in (если есть прод-данные) → ожидать silent bootstrap (cross-device); (b) свежая регистрация → Home opens → newcomer celebration с полным fanfare; (c) добавить 5-й distinct drink → возврат на Home → experimenter celebration; (d) tap Nice! → dismiss анимируется; (e) auto-dismiss работает на 4s.

---

**Previous update:** 2026-05-25 — closed C84 polish v2 (VM caching fix + Language row). Два направления:

1. **VM caching в RootView (`MainAuthenticatedShell` + `MainTabViewModels.make(...)`).** Корневой fix к user-репорту «зашёл в All Achievements → Settings → сменил тему → вернулся → пустой экран только с back-button и заголовком». Root cause: `RootView.body` читает `@AppStorage(AppTheme.storageKey)` через `.preferredColorScheme(_:)`. Любая запись (theme change, debug entitlements) или profile mutation re-эвалюирует `case .main` → старая `mainTab(...)` функция строила фрешевые `HomeViewModel` / `ChartsViewModel` / `CalendarTabViewModel` / `GeoMapTabViewModel` на каждый pass. `MainTabView` struct identity оставался стабильным (selectedTab, pushed `navigationDestination` выживали), но VM ссылки менялись — pushed `AllAchievementsView` re-render'ился против brand-new VM с пустым `progresses` под уже pinned navigation title. Fix: новая private struct `MainAuthenticatedShell` владеет `@State private var vms: MainTabViewModels`, инициализируется один раз через `_vms = State(initialValue: MainTabViewModels.make(...))` в `init`. SwiftUI использует `initialValue` только при первой инстанциации; subsequent re-init'ы (от parent re-eval'ов) строят throwaway VMs которые сразу discard'ятся — pre-existing storage сохраняется. Все VM `init`'ы listener-less (heavy work в `start()` под `hasStarted` guard'ом), throwaway construction безопасна. Invalidation: `.id(user.id)` на call-site — sign-in/out гарантирует fresh shell identity → fresh VMs. Profile edits на same user (currency, country, avatar) → same `user.id` → same VMs → existing `.onChange(of: profile.X)` propagators (`HomeViewModel.updateBaseCurrency(_:)` etc.) делают свою работу без VM swap. **Closes** два debt'а сразу: `theme-change-empty-page-bug` и `reactive-base-currency-partial-fix-c68polishv1` (тот же root cause). `c68-polish-v1-infrastructure-only` теперь становится «настоящим» fix'ом, а не infrastructure-only — `updateBaseCurrency` методы наконец fire'ят на стабильном VM с FX snapshot'ом.
2. **Language row в Settings → Preferences (deeplink в iOS Settings).** User вопрос «как поменять язык, надо ли явный пункт?» — да. Apple HIG явно рекомендует deeplink в iOS Settings вместо in-app picker'а (Telegram/Spotify/Discord — этот же паттерн); iOS auto-генерирует per-app language picker для приложений с multi-`*.lproj` resources (мы шипуем `en` + `ru` через `Localizable.xcstrings`). Новая строка в `preferencesSection` после Base currency, перед My Catalogs: `Button` → `openURL(URL(string: UIApplication.openSettingsURLString)!)`. Trailing glyph **`arrow.up.right`** (вместо дефолтного `chevron.right`) — signals «leaves the app». Trailing value — language autonym (`Locale(identifier: code).localizedString(forLanguageCode: code)?.localizedCapitalized`): «English» / «Русский». Деliberately autonym, не translation в current locale, чтобы матчить терминологию iOS Settings → Coffee → Language на обеих сторонах hop'а. +2 l10n keys (`settings.preferences.language.row` + `settings.preferences.language.a11yHint`).

Build green, achievement + home VM test suites зелёные. Manual smoke: (a) повторить bug-flow (Home → All Achievements → Settings → theme → back) — ачивки на месте; (b) Edit Profile → currency → Save → totalSpent в Home пересчитывается без force-quit; (c) Settings → Preferences → Language → открывается iOS Settings → Coffee → Language с автогенерированным RU/EN picker'ом.

---

**Previous update:** 2026-05-25 — closed C84 polish v1 (achievement visuals + sheet redesign по user-фидбеку). Четыре направления:

1. **Strip medal pip (Home).** `AchievementSlotView.cornerPip` стал универсальным: `lock.fill` (`textSecondary`) для locked, **`medal.fill` (`brandAccent`)** для unlocked. Та же 18pt disc-форма + offset обоих стейтов — strip silhouette остаётся ровным шельфом, state-decorations меняются только цветом + глифом. Закрывает «надо понимать что это ачивка» pain point.
2. **Tile icon-chip + medal swap.** `AchievementGridTile` теперь рендерит SF Symbol внутри fixed 40×40 `RoundedRectangle(cornerRadius: 12)` backplate (`Color.white.opacity(0.18)` glass для unlocked, `brandPrimary.opacity(0.08)` paper-tint для locked). Icon foreground `brandAccent` → **`textOnBrand`** (auto-flips: cream-on-espresso в light, near-black-on-cream в dark). Corner badge `checkmark.seal.fill` → **`medal.fill`** в `brandAccent` на маленьком `textOnBrand` диске. Решает три проблемы C84: (a) разная intrinsic width SF Symbols больше не сбивает Y-anchor title row (chip frame absorb'ит вариативность), (b) gold-on-cream в dark mode не washing out (glass chip изолирует icon от gradient'а), (c) единая medal-иконография strip ↔ tile.
3. **Detail sheet redesign — full rewrite (`AchievementDetailSheet.swift`).** Hero zone (240pt full-bleed) + body zone:
    - **Unlocked hero:** `LinearGradient(brandPrimary → brandSecondary, topLeading → bottomTrailing)` + 5 static SF `sparkle`/`circle.fill` decorations (`brandAccent`/`Color.white` low opacity) + 96pt gold `brandAccent` medal disc на 150pt blurred halo (`brandAccent.opacity(0.35)` blur radius 24) + symbol в `textOnBrand` + title `.title2.rounded.bold` под медалью в `textOnBrand`. Top-trailing: status pill `medal.fill` + «Получено» в `brandAccent` на `textOnBrand`-tinted capsule.
    - **Locked hero:** flat `surfaceRaised` (no gradient = «not yet»). Same 96pt area, но как circular progress ring (`brandPrimary.opacity(0.15)` track + `brandPrimary` arc через `.trim(from: 0, to: progress.fraction)`, `lineWidth: 6`) с symbol в `textTertiary` внутри. Title в `textPrimary`. Top-trailing pill: `lock.fill` + «X of Y» count в `textSecondary` на `brandPrimary.opacity(0.10)` capsule (для newcomer count скрыт, остаётся только lock glyph).
    - **Body zone (под hero на `backgroundSecondary`):** 1-line **brand-voice description** (8 новых ключей `achievement.X.sheet.description` — поэтические single-sentence «Curiosity has a flavour» / «У любопытства есть вкус» и т.д., distinct от длинных rule-copy `achievements.X.description` которые остаются на All Achievements grid tile) + один visual anchor: для unlocked — старый stat capsule (chart icon + per-id sentence, identical визуал из C82 для continuity), для locked — новый `progressCard` (`RoundedRectangle(cornerRadius: 16)` на `surfaceRaised` + 0.5pt `borderSubtle`: `ProgressView(value:)` + integer percent label + per-id hint inline через existing `achievement.hint.X` keys). Hint больше не free-floating параграф ниже бара — встроен в card, убирает дубль с description.
    - **No bottom CTA.** «Add coffee» уже есть на Home; «Share» отложен в Phase 10 release prep (новый debt `achievement-share-deferred-phase10`). Hero + body card дают визуальный вес без button overhead.
4. **L10n.** +11 новых ключей (8 brand-voice descriptions × 2 lang + `achievement.detail.status.earned/locked` × 2 lang).

Brand-voice фразы (final, согласованы с user):
- newcomer EN «Welcome to your coffee journey.» / RU «Добро пожаловать в свою кофейную историю.»
- experimenter EN «Curiosity has a flavour.» / RU «У любопытства есть вкус.»
- morningPerson EN «Mornings, brewed by you.» / RU «Утро, заваренное тобой.»
- drinkLover EN «One sip, and you knew.» / RU «Один глоток — и всё ясно.»
- streakKeeper EN «Ten days, one ritual.» / RU «Десять дней, один ритуал.»
- bigSpender EN «Small daily joys add up.» / RU «Маленькие радости складываются.»
- explorer EN «The city, one cup at a time.» / RU «Город — по одной чашке.»
- traveller EN «Coffee speaks every language.» / RU «Кофе говорит на всех языках.»

Tile description **намеренно не трогали** (lineLimit 3 + minHeight 188pt) — user попросил «никаких скачков высоты», truncation редкое. Build green, все achievement test suites зелёные.
**Active phase:** Phase 9 — Notifications / Shortcuts / Siri. Phase 8 закрыта (C81 ✅, C82 ✅, C83 ✅, C84 ✅ + polish v1 ✅ + polish v2 ✅, C85 ✅, C86 ✅).
**Next checkpoint:** `guest-upgrade-link-account-ui` — единственный оставшийся долг с жёстким дедлайном на Phase 9. Перед стартом самой Phase 9 развести её scope: в `phase-plan.md` она про release prep (локализация, App Store, аналитика, push, iPad, виджет), в этом файле — про notifications/Shortcuts/Siri.

**Backend-сессия 2026-08-21** закрыла три долга разом: рантайм функций поднят до Node 22 (дедлайн Node 20 был 2026-10-30), добавлена `userDeleted` — каскадное удаление Firestore-дерева и Storage-блобов при удалении аккаунта, вычищен мёртвый Firestore-путь FX. Детали дизайна каскада — в `docs/cloud-functions.md`.

## Snapshot

- **Phase 0 — Foundation** ✅ — Firebase Auth/Firestore/Functions/Crashlytics/Privacy Manifest, ServiceContainer DI, design system, models (Money/Place/Record/UserProfile), bundled catalogs, FX, Firestore rules, String Catalog.
- **Phase 1 — Onboarding & Auth** ✅ — Email+password, Google, Apple. Welcome screen + анонимный режим — отложены (см. debts).
- **Phase 2 — Home v1** ✅ (по литере). C29 (Firestore-rules integration tests) blocked Java JDK.
- **Phase 3 — AddRecord (custom drink/size/place + photo + rating + numpad)** ✅ — C30–C37 closed. Photo flow проверен end-to-end 2026-08-21 на боевом бакете: загрузка кладёт блоб в `users/{uid}/records/{recordID}/`, удаление записи вычищает его через `recordDeleted`.
- **Phase 4 — Charts** ✅ — C39–C51 closed, CSV/PDF export с Premium-gating через `EntitlementsService.canExportPDF()`.
- **Phase 5 — Calendar** ✅ — C52–C56 closed (month grid + day-detail + agenda).
- **Phase 6 — GeoMap** ✅ — C57–C65 closed (Pins + Countries modes, ISO overrides, country prefill в AddRecord).
- **Phase 7 — Settings** ✅ v1 done — C73–C77 + C77 polish v1/v2 + C79 + C80 closed; C78 dropped (см. `c78-data-section-dropped`). Settings tab live: Account + Appearance + Preferences (Base currency, My Catalogs CRUD) + About (Contact us drill-down + Share app) + footer (SF-Symbol hero + Coffee + version → What's New + Terms · Privacy + copyright). Rate on App Store row removed in C80 (см. `app-review-prompt-contextual-trigger`); Export records as CSV row removed in C80 (Charts → RecordsSheet still exports per-slice). Notifications (Phase 7.5), Shortcuts/Siri, App icon picker, Subscription — отложены в Phase 9/10.
- **Phase 8 — Achievements** ✅ — C81 ✅ (drop tier + unlockedAt; render order = catalog declaration order). C82 ✅ (`AchievementProgress` + per-id evaluator + locked-state hint copy + detail sheet locked branch). C83 ✅ + polish v1 ✅ (home strip horizontal scroll redesign + circular progress rings + view-all → `AllAchievementsView` placeholder; polish v1 — strip bleed'ит к краям экрана + unlocked-first ordering в strip и full screen). C84 ✅ + polish v1 ✅ + polish v2 ✅ (All Achievements full screen с 2-col `LazyVGrid` of `AchievementGridTile`; polish v1 — universal medal/lock corner pip на strip, icon-chip backplate + `textOnBrand` foreground на tile, full sheet redesign с hero gradient + sparkles + halo / progress ring + status pill + brand-voice 1-line description + stat/progress card; polish v2 — cross-cutting `MainAuthenticatedShell` для caching VMs в `RootView` (закрыл «empty Achievements after theme change» user-bug + `reactive-base-currency-partial-fix-c68polishv1` debt) + Language row в Settings → Preferences с deeplink в iOS Settings). C85 ✅ (`UnlockEventStore` UserDefaults + diff-detection state machine с `hasObservedRecords` gate + count-based bootstrap heuristic для cross-device suppression + `UnlockCelebrationView` overlay с SF particles, haptics, auto-dismiss 4s, multi-unlock queue, hooked в `MainAuthenticatedShell`). C86 ✅ (sticky-celebrated state в detail sheet для transient-rule newcomer'а + single-`GeometryReader` collapse в celebration sparkle layer + multi-unlock burst test). `coffee.md` Phase 8 storytelling — отложено до явной просьбы (workflow rule).
- **Phase 9 — Notifications / Shortcuts / Siri** — pending. Активная фаза.
- **Phase 10 — Subscription / App icons / Release prep** — не начат.

## Known debts

Короткие записи с `id` для ссылок из коммитов / decisions. Резолв = удалить bullet (история — в git log).

- **`account-delete-cascade-unverified`** — `userDeleted` задеплоена и покрыта юнит-тестами, но вживую ни разу не срабатывала. Проверить на тестовом аккаунте: завести гостя, добавить пару записей с фото, удалить аккаунт из Settings → Account, убедиться что в консоли исчезли и `/users/{uid}` со всеми subcollections, и блобы под `users/{uid}/`. До проверки считать GDPR-ветку закрытой только на бумаге.
- **`account-delete-silent-reauth`** — на `AuthError.requiresRecentLogin` сейчас alert "Sign out + sign back in + retry". Идеальный UX — silent re-auth через сохранённый refresh token / Apple credential / Google ID token. ~150–200 LoC + provider detection. Phase 9 если smoke реальных юзеров покажет friction.
- **`c29-firestore-rules-tests`** — `@firebase/rules-unit-testing` требует Java JDK 11+, на машине нет. Phase 0 leftover. Решается отдельной установкой.
- **`geomap-countries-metal-leak`** — watch на 177 NE 110m polygons через iOS 17 SwiftUI Map. Если smoke покажет hitching — fallback план: переписать `CountriesMapView` через `UIViewRepresentable<MKMapView>` + `MKPolygon` (~150 LoC representable + ~80 LoC миграции).
- **`geomap-search-deferred`** — поиск по своим записям (drink / city / place name → tap → zoom + select pin). Отдельный C-чекпоинт после Phase 6, scope не зафиксирован.
- **`charts-many-items-scaling`** — Top-N + synthetic "Other" bucket для `groupBy = .country` у traveller-юзера (>15 items в donut/bar становится нечитаемо). Делать только если smoke реальных юзеров покажет необходимость.
- **`charts-drink-icon-confusion`** — `cup.and.saucer.fill` сейчас в трёх местах (measure cups + groupBy drinkType selector + donut center decoration). Кандидаты: `mug.fill` / `leaf.fill`. Polish-чекпоинт после стабилизации Phase 4.
- **`donut-carousel-peek-at-rest`** — peek соседних слайдов виден во время drag, исчезает at rest. 3 попытки полировки не сошлись. Visual, не functional. Deferred.
- **`home-insights-i3-i5-i6-roadmap`** — план Home v2 (`~/.cursor/plans/home_v2_redesign_a84330ea.plan.md`) описывал I3 Travel coffee / I5 Discovery / I6 Spend rhythm. В реализации (C67) их заменили на favouriteCity / bestRatedDrink / favouritePlaceType. Roadmap для будущих C: настоящий travel-distance insight (требует profile.homeCity или geohash), spend-rhythm chart, discovery counter ("tried N of M bundled drink types").
- **`dev-account-orphan-records`** — у dev-аккаунта `kolpGhkjsZhpoX5FOxRPfbhYsoM2` есть записи с `record.date < profile.createdAt` (4 из 6). Старые testdata, сделанные до того, как закрепили инвариант "никаких записей до регистрации". Чистка вручную в Firestore консоли когда удобно.
- **`edit-record-cross-tab`** — отложено пользователем 2026-08-21, отдельный C-чекпоинт («C101b») без даты. Просмотр закрыт в C101a, осталось редактирование: `AddRecordView` с `editingRecord: Record?` (как в legacy `ce50ddc:CalendarTabView`), кнопка «Изменить» в шите детали и swipe-Edit рядом с Delete во всех четырёх списках. Дорогая часть — фото: `DraftPhoto` моделирует только локальные JPEG-байты, для edit нужно уметь представлять уже загруженный блоб по URL, отличать его от нового и удалять из Storage то, что пользователь убрал. Пока долг открыт, `RecordRepository.update(_:)` остаётся мёртвым кодом — его не вызывает ни одна ViewModel.
- **`record-row-custom-size`** — `ChartsRecordRow` резолвит размер только против системного каталога, поэтому запись с кастомным размером в списке идёт без размера, а в шите детали (C101a) — с ним. Не противоречие, но строку стоит перевести на `DrinkSizeChoice.resolve` при C101b, когда кастомные размеры и так будут прокинуты во все контейнеры.
- **`calendar-charts-swipe-corner-radius-quirk`** — `List(.insetGrouped) + .swipeActions` рендерит прямоугольный край Delete-кнопки на ~1 секунду до того, как round mask догоняет. Visual, не functional. Корень — UICollectionView clipping. В C77 polish v1 уже написан кастомный `SwipeableRow` (`Features/Settings/Presentation/MyCatalogs/SwipeableRow.swift`, `DragGesture` + clip-by-card) — можно промоутить в design-system и подменить им `swipeActions` в Charts/Calendar/GeoMap при `edit-record-cross-tab`.
- **`app-review-prompt-contextual-trigger`** — C80 убрал "Rate on App Store" строку из Settings → About. Apple HIG прямо рекомендует не давать prominent rate-this-app row: `SKStoreReviewController.requestReview()` имеет квоту 3 prompt/year/user и silently no-ops после, так что лучше тратить эти 3 шанса на momenты delight, а не на manual tap. **Когда триггерить:** после положительного действия, не сразу при первом запуске. Кандидаты: (1) после `recordsCount % 50 == 0` (юзер вернулся за 50-й чашкой — явный engagement), (2) после первого Achievement unlock (uplift момент), (3) после успешного export CSV из Charts (юзер активно использует данные). Apple-best-practice — combine: trigger fires только если все три условия min-thresholds. ~30 LoC + dependency на `requestReview` env. Phase 9 / 10 release prep.
- **`app-icon-picker-phase10`** — C80 deferred. App icon picker (light / dark / brand-coloured variants) — премиум-only фича, нет ассетов сегодня. Делать когда (1) есть финальный AppIcon design + 2-3 вариации (designer task), (2) Phase 10 Subscription готов гейтить через `EntitlementsService.canPickAppIcon()`. Технически — `UIApplication.shared.setAlternateIconName(...)`, ~50 LoC + Info.plist `CFBundleAlternateIcons`. Phase 10.
- **`achievement-share-deferred-phase10`** — C84 polish v1 deferred. Sheet-level "Share Award" affordance (как в Apple Fitness award detail) скипнут до Phase 10. Чтобы делать right — нужен `ImageRenderer` сценарий с дизайном квадратной 1080×1080 social-card (badge + title + date + brand watermark) + `ShareLink(item:)` обёртка, ~100-150 LoC + 2-3 итерации дизайна (что уместить в 1080×1080). До soft-launch неясно, шарят ли вообще ачивки в кофейном app'е (это не Strava с прайдом «пробежал 10 км»). Если smoke с реальными юзерами в Phase 10 покажет интерес — добавляем. Альтернатива минимум — текстовый `ShareLink(item: "I unlocked X in Coffee — visited 11 places ✨")` за ~10 LoC, но без image renderer'а это слабее визуально и потенциально отпугнёт от полноценной реализации позже.
- **`phase10-legal-content-and-hosting`** — все ссылки в Settings → About + footer сейчас плейсхолдеры (`AppLinks.swift` → `https://example.com/coffee/privacy`, `https://example.com/coffee/terms`, `support@example.com`, App Store ID `0000000000`). Перед App Store submission (Phase 10 release prep) надо: (1) написать Privacy Policy текст (можно через [termly.io](https://termly.io) / [iubenda.com](https://iubenda.com) / [app-privacy-policy-generator.firebaseapp.com](https://app-privacy-policy-generator.firebaseapp.com) — заполнить форму, выгрузить HTML), (2) написать Terms of Service (опционально для бесплатной v1, обязательно к Phase 10 Subscription), (3) хостить оба HTML на GitHub Pages в репо типа `coffee-legal` (бесплатно), (4) зарегистрировать support-email (Cloudflare Email Routing → forward на личный Gmail — бесплатно, выглядит профессионально), (5) после первого Apple-build получить Apple ID — заменить `0000000000` в `appStoreProductURL`. После всех 5 шагов — один-edit-one-file правка в `Features/Settings/Domain/AppLinks.swift`. Apple App Store **обязательно требует** работающий Privacy URL на submission для приложения с Auth + аналитикой (у нас Firebase Auth + Firestore + Crashlytics). Hard deadline — Phase 10.
- **`guest-upgrade-link-account-ui`** — Firebase service-слой готов к upgrade'у анонимного аккаунта в постоянный с сохранением UID и всех данных (`AuthService.linkEmail(_:password:)` + `AuthService.link(with: ExternalCredential)` уже wired, `FirebaseAuthService` использует `User.link(with:)` под капотом — записи `/users/{anonUID}/records/...` остаются на месте, к UID привязываются email/Apple/Google credentials). НО **UI этой функциональности нет** — `linkEmail` / `link(with:)` не вызываются ни из одной ViewModel'и. Гостю некуда нажать чтобы сохранить свой прогресс. Без этого pathway, гость, осознавший после 50 записей что хочет переехать на email-аккаунт, может только sign out → register → потерять всё (новый UID, другие записи). Требуется к Phase 9 release prep: (1) **Settings → Account для гостя** — вместо «Sign out / Delete account» показывать `Sign up to keep your records` (drilldown на email+password form → `linkEmail`) + `Sign in with Apple/Google` (→ `link(with:)`); (2) **soft-prompt bottom sheet** после first achievement / 10-го record — «Тебе будет жалко это потерять. Создай аккаунт за 30 секунд» с CTA на тот же flow; (3) **error handling для `credentialAlreadyInUse`** — если linked email уже у другого user'а, нужен fallback UX «we found existing account — transfer your guest data?» (по сути merge, нетривиально — отдельный sub-debt, MVP может просто блокировать с "use a different email"); (4) **orphan anonymous accounts cleanup** — для гостей которые tap'нули sign-out (UID становится unreachable) или потеряли Keychain через iOS reset (token потерян, но Auth-запись жива) — scheduled Cloud Function через 12 мес inactivity, вызывающая `admin.auth().deleteUser(uid)`; сам каскад данных уже делает `userDeleted`, так что писать надо только обход неактивных аккаунтов. ~250-350 LoC + 2-3 итерации копий. Hard deadline — Phase 9 (без upgrade-path'а гостевой режим даёт false promise: «попробуй без аккаунта» → 100 записей → tap sign-out → потеря всего → 1-star review).

## Open decisions

- **`final-free-premium-split-phase8-10`** — Phase 7 закрыта (см. `phase-plan.md` § Phase 7). Phase 3 и Phase 4 закрыты (D2 + D11). Phase 8 (Achievements) и Phase 10 (Subscription) — не зафиксированы.
- **`i18n-target-locales`** — ориентир 8 языков (en, ru, es, de, fr, it, pt-BR, ja), но финальный список не подтверждён. Phase 0/9.
- **`achievements-client-vs-cloud-function`** — предварительно client-only через `AchievementEvaluator` (уже работает), но окончательно не подтверждено. Phase 8.
- **`coffee-passport-feature`** — лента visited countries в виде штампов с датой first visit + cups counter. Эмоциональный hook + social-share material. Принадлежит Phase 8 / GeoMap cross-link. Scope не зафиксирован.
- **`units-toggle-deferred-indefinitely`** — Phase 7 / C76 закрыли БЕЗ Units toggle. Honest YAGNI: реальная польза только для US (~10% audience), `MeasurementFormatter(usage: .asProvided)` уже locale-локализует символ. **Триггер реинтродукции** — реальный пользовательский запрос от US-audience (TestFlight feedback / App Store review).
- **`i9-passport-tile-placeholder`** — план Home v2 указывал "I9 Passport — заглушка `Coming with Phase 8`" 9-я плитка в grid'е. Отложено. Альтернатива — surface через GeoMap tab tile + deeplink из Home. Закрываем при Phase 8 / Coffee Passport решении.
- **`apple-developer-program-purchase`** — Sign in with Apple end-to-end не тестировался: и на реальном iPhone, и на симуляторе flow упирается в `AKAuthenticationError -7022` / `ASAuthorizationError 1000`. Причина серверная: bundle id `com.andreidev.Coffee` не зарегистрирован у Apple как SIWA-capable App ID, а такая регистрация делается только под платным Apple Developer Program ($99/год) через `developer.apple.com` Portal → Identifiers → Capabilities → "Sign In with Apple". Personal Team (бесплатный Apple ID) этой возможности не даёт. Решение зафиксировано — отложить до Phase 10 release prep, когда Developer Program всё равно становится обязательным (TestFlight, push, StoreKit 2 sandbox). До оплаты: (1) SIWA кнопка в UI остаётся — заработает автоматически после Portal-регистрации без правок в коде; (2) тестировать auth flow через Email/Password + Google; (3) для запуска на реальном iPhone сейчас на локальной машине применён **uncommitted workaround**: `Coffee.entitlements` без `applesignin` capability + `DEVELOPMENT_TEAM = SWG2DG249T` в `project.pbxproj` (Debug + Release) — **не коммитить эти правки**, перед коммитом любой Phase 9 работы делать `git checkout -- Coffee.entitlements Coffee.xcodeproj/project.pbxproj`. После оплаты Developer Program: добавить App ID в Portal с SIWA capability → в Firebase Console → Authentication → Sign-in method → Apple заполнить Services ID + приватный ключ → SIWA заработает на устройстве и в симуляторе без изменений в коде.
- **`c78-data-section-dropped`** — закрыто 2026-05-24. Phase 7 / Settings → Data секция целиком удалена из roadmap. Логика: (1) **Clear cache** не имеет user-facing значения сегодня (Firestore сам LRU-управляет своим offline-кэшем 100 MB cap, image previews — Phase 9 long-pole), кнопка путала бы юзера ("я что-то ломаю?"). (2) **Export CSV** уже работает в Charts → RecordsSheet (per-slice, C50). Дублировать отдельной секцией ради одной строки — UI-overhead. Решение: одна строка **"Export records as CSV"** в About (C79), запускает `ChartsCSVExporter.format(allRecords)` → `UIActivityViewController` без drill-down. Покрывает GDPR/data-portability trust signal без отдельного раздела. PDF / JSON export — Premium, отложены до Phase 10.

## Next steps

1. **Phase 8.5 продолжение — C98 / C99 + wrap.** C91 not-reproduced, C92 (Account merge + Google avatar) ✅, C93 (unified Home tiles) ✅, C94 (AccountHeader polish + #2 deferred) ✅, **C95 (AddRecord part 1: inline pickers + smart defaults + section icons + brand-amber CTA + place-type drop) ✅**, **C96 (AddRecord part 2: auto-detect on appear + reverse-geocoded address overlay + POI-derived placeTypeID + numpad medium detent) ✅**, **C97 (AddRecord part 3: 3-step wizard W3-A) ✅**. AddRecord chain полностью закрыт. После manual-smoke C97 — celebration / welcome:
    - **C98** — Post-save celebration system: silent toast (every save) + counter rolls + milestone celebrations для cup/country/place/streak/currency/expensive (#6 variant E).
    - **C99** — Welcome v2: 5 animated pages (cups stack, globe, donut, medals, privacy) в стиле `UnlockCelebrationView`, +10 l10n keys (#15). ✅
    - **C100** — Map UX overhaul: **C100a** (country prefill + offline-tolerant Select) ✅, **C100a.1/.2** (currency-follows-country, capital-as-prefill, long-press coords, day-level date validation) ✅, **C100b** (centre-pin paradigm + nearby sheet + smart POI cache) ✅, **C100c** (контраст + trailing-колонка + camera-follow + «твои места» + хаптик) 🟡 ждёт smoke.
    - **wrap** — обновить phase-status / phase-plan, закрыть все 25 баг-id, подготовиться к Phase 9 spec session.

2. **`guest-upgrade-link-account-ui`** — последний долг с hard deadline на Phase 9. Сервисный слой готов, UI нет: гостю негде нажать «сохранить прогресс». Детали scope — в bullet'е долга.

3. **Phase 9 spec session — Notifications / Shortcuts / Siri.** Открыть `phase-plan.md` § Phase 9, согласовать scope C-чекпоинтов: (a) local notifications (morning prompt «время записать вчерашний кофе?», streak risk reminder), (b) Siri Shortcuts donation для AddRecord («Hey Siri, log a coffee»), (c) optional `App Intents` exposure для Spotlight / Shortcuts app. Решения по premium-gating уже в `phase-plan.md` § final-free-premium-split.

4. **`coffee.md` Phase 8 storytelling section** — если пользователь явно попросит. Workflow rule запрещает trogать `coffee.md` без explicit request, поэтому отложено как pending tag.

**Инфраструктура разблокирована 2026-08-21** — правило «спрашивать про Blaze в начале сессии» больше не действует. Photo flow и рантайм закрыты в тот же день. Осталось из этой ветки: перевод billing-аккаунта из free trial в pay-as-you-go до истечения 90 дней.
