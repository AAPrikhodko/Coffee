# Phase Plan — карта фаз 0–10

Этот документ — стабильная карта фаз развития приложения Coffee. Он описывает **что должно быть сделано** в каждой фазе и какие ключевые развилки нужно решать. Документ меняется редко — только когда мы пересматриваем стратегию.

## Как это читать

- [coffee.md](../coffee.md) — это **product spec**: пожелания и описание UI/UX. Не roadmap.
- [docs/phase-plan.md](phase-plan.md) (этот файл) — это **roadmap фаз**.
- [docs/phase-status.md](phase-status.md) — это **живой статус**: что уже сделано, что в работе, что заблокировано. Обновляется в конце каждой сессии.
- [docs/phase1-xcode-setup.md](phase1-xcode-setup.md) — чек-лист ручных шагов в Xcode/Firebase Console для Phase 1. Уже выполнен.
- [docs/cloud-functions.md](cloud-functions.md) — оперативное руководство по Cloud Functions (deploy, эмулятор).

## Принципы развития

1. **Phase 0 = фундамент.** Все решения, которые в ней принимаются, влияют на множество последующих фаз. Изменить их позже стоит на порядок дороже.
2. **Качество выше скорости.** Цель — приложение мирового уровня и публикация в App Store, а не быстрый прототип.
3. **Каждая фаза — самодостаточный кусок.** Фаза не считается закрытой, пока: код покрыт тестами, локализация на месте, дизайн-токены применены везде, нет известных регрессий.
4. **Кросс-фазные зависимости фиксируем явно** — см. отдельную секцию ниже.

---

## Phase 0 — Strategy & Foundation

**Назначение:** определить стратегические решения, единые модели данных и инфраструктурный слой, на которых строится всё остальное.

**Scope:**

- Бэкенд (Firebase: Auth, Firestore, Functions, Crashlytics, Remote Config, FCM).
- Идентификатор пользователя — Firebase UID.
- Базовые модели: `Record`, `UserProfile`, `Money` (Decimal + ISO-4217), `Location.Place` (структурированный, ISO-alpha-2 `countryCode`), каталоги (`CatalogDrinkType`, `CatalogDrinkSize`, `CatalogPlaceType`).
- Базовая валюта пользователя + конвертация через FX-снапшоты (`FXService`, `/fx/{date}` Firestore + Cloud Function `fxRefresh`).
- Дизайн-система: `AppColors`, `AppSpacing`, `AppShape`, `AppShadow`, `AppIcon`, `AppButton`, `AppCard`, `AppDivider`, `EmptyState`, `ListRow`, `InfoBanner`.
- DI через `ServiceContainer` + протокольные сервисы.
- Локализация через String Catalog (`Localizable.xcstrings`).
- Offline persistence — встроенный механизм Firestore SDK.
- Privacy: `PrivacyInfo.xcprivacy`, явные разрешения на location/notifications.
- Crashlytics + Analytics-схема событий (без самих событий — их вставляем по ходу).
- Firestore Security Rules + integration tests против эмулятора.

**Ключевые развилки и рекомендации:**

- Бэкенд → **Firebase**. CloudKit отрезает Android, у Supabase слабее мобильный SDK.
- Identity → **Firebase UID**. Никаких клиентских UUID для пользователя.
- Place model → **структурированные поля** (`countryCode` ISO-alpha-2, `countryName`, `city`, `formattedAddress`).
- Базовая валюта → **per user** (`UserProfile.baseCurrencyCode`); запись хранит цену в исходной валюте, агрегаты конвертируются через FX-снапшот.
- Источник курсов → внешний API (Frankfurter), снапшот в `/fx/{date}` ежедневно через Cloud Function.
- iOS таргет → **iOS 17.4+** (Swift Charts, Observation, MapContentBuilder).
- Offline → **Firestore offline persistence**, без собственного outbox.
- Аналитика → **TelemetryDeck** (privacy-friendly) + Firebase Crashlytics; Mixpanel не нужен.

---

## Phase 1 — Onboarding & Authentication

**Назначение:** довести пользователя от первого запуска до готового профиля.

**Scope:**

- Welcome / feature tour: 3 экрана. Статика + лёгкие SF Symbols-анимации, без Lottie.
- Auth: **Email + password**, **Sign in with Google**, **Sign in with Apple** (для App Store обязательно при наличии стороннего auth), **анонимная Firebase Auth** для "посмотреть без регистрации".
- Password reset, email verification.
- Согласие на Privacy Policy / Terms of Service на финальном шаге регистрации.
- Создание `UserProfile`: имя, фамилия, страна (по умолчанию из `Locale.current.region`), базовая валюта.
- Запросы разрешений на geolocation и push — паттерн "explain → ask".

**Ключевые развилки и рекомендации:**

- Можно ли использовать без аккаунта → **да, через анонимную Firebase Auth** + предложение upgrade. Снижает drop-off.
- Локализация онбординга → **8 языков сразу**: en, ru, es, de, fr, it, pt-BR, ja.
- Welcome-экранов → **3**, не больше.
- Формат welcome → **статика + SF Symbols**, без Lottie.
- Спрашивать страну → **да, один раз**, дефолт из `Locale.current.region`.

---

## Phase 2 — Home

**Назначение:** главный экран. Идентичность пользователя, краткие статистики, быстрый ввод нового напитка.

**Scope:**

- Identity header: аватар (или инициалы), имя, страна, "member since {month year}".
- Achievement badges (превью топ-3, тап → раздел "All achievements" в Phase 8).
- Stats hero — lifetime cups + lifetime spent в базовой валюте, с disclosure про unconverted records.
- Trends:
  - Cups за последние 10 дней + %-change vs предыдущих 10 дней + sparkline.
  - Favourite drink за 90 дней + pie chart топ-5 (без подписей секторов).
  - Spent за последний год (rolling-365) + bar chart по месяцам.
- Каждый блок trend по тапу открывает соответствующую детальную страницу (пересекается с Phase 4 Charts).
- Recent activity — последние 5 записей.
- Sticky CTA "Add coffee" → Phase 3 AddRecord.

**Ключевые развилки и рекомендации:**

- Глобальный диапазон trends (7d / 30d / 90d / all) → **глобальный селектор в шапке Home**, а не на каждой карточке.
- Анимация unlock-достижения → **полноэкранная модалка с конфетти** + персист "показано" в `UserDefaults`.
- Layout → **`ScrollView` + `LazyVStack`**, sticky identity header. Без `List`.

---

## Phase 3 — Add Record

**Назначение:** добавление новой записи (напиток + место + цена + дата + место).

**Scope:**

- Drink type / drink size / place type — pickers с базы каталогов **и** возможностью добавить свой (custom). Custom-сущности живут в отдельных коллекциях с `ownerId: String?` (nil = системные, UID = пользовательские).
- Поле цены: custom numpad-ввод (как Apple Wallet) с крупными цифрами и символом валюты. Валидация `> 0`.
- Валюта: `Picker` с возможностью добавить/найти кастомную ISO-4217.
- Дата: `DatePicker` с верхней границей `today`. Запись в будущем запрещена.
- Карта: live `Map(position:)` (iOS 17+), preview → DetailMap + Search (Phase 0 Location module).
- Опциональные поля: одно фото (`PhotosPicker`), 5-звёздочный rating, текстовая заметка.
- Кнопка "Save" — сохранение в Firestore через `RecordRepository`. Offline → стандартная Firestore persistence + visible feedback "saved locally, will sync".

**Ключевые развилки и рекомендации:**

- Кастомные сущности → **отдельные Firestore коллекции** (`drinkTypes`, `drinkSizes`, `placeTypes`) с `ownerId`. Не вкладываем в `UserProfile`.
- Сохранение оффлайн → **Firestore offline persistence**. Свой outbox — преждевременная оптимизация.
- Карта в форме → **live SwiftUI Map** (iOS 17+).
- Ввод цены → **custom numpad**.
- Фото → **одно (Free)**, несколько (Premium).
- Рейтинг → **5 звёзд опционально**.

---

## Phase 3.5 — Places-first map (C38, C38.1)

**Назначение:** между-фазовая полировка центрального флоу. До C38 карта была утилитарным
drag-pin'ом; после — визитной карточкой приложения. C38.1 — следом, фиксы по итогам
manual-smoke'а в симуляторе (стабильность VM + таймаут CLGeocoder). Закрыта парой сессий
перед стартом Phase 4.

**Scope:**

- 3 блокирующих бага в AddRecord: пустой sheet при первом тапе, MapControls
  (zoom +/-), стagging address card — все исправлены.
- Search: переход на Apple-стандартный `MKLocalSearchCompleter` + `MKLocalSearch.Request(completion:)`
  two-step pattern. Bias по реальному viewport карты.
- POI layer: `MKLocalPointsOfInterestRequest(.cafe + .bakery)` вокруг текущего bbox.
  Аннотации с tap-to-select без geocoding lag.
- Snap-to-POI: при дрэге пина в радиус 30m любого видимого POI — address card
  свапается на name+address POI, geocoder пропускается.
- Recent places: новая subcollection `/users/{uid}/recentPlaces/{rid}` (cap 5),
  best-effort upsert после успешного `submit()`, отдельная секция в search-sheet.
- Address card: country flag emoji + district (`subLocality`) + полный адрес.

**Ключевые архитектурные решения:**

- Search refactor → **two-step** (suggestions cheap + resolve единичный) сохраняет
  API-квоту и даёт мгновенный отклик. Apple-канон.
- POI cap=20 + дебаунс 600ms на camera idle → защита от MK quota.
- Snap radius = 30m → совпадает с Apple Maps default.
- Recent places hook → **best-effort** (`try? upsert`); фейл репозитория не
  поллютит уже сохранённую запись.

**C38.1 — постфактум-фиксы по итогам manual-smoke'а:**

- `LocationDetailMapView` владеет VM через `@State` + `@autoclosure` init —
  `AddRecordView`'s `@Observable` тело-ребилды больше не пересоздают
  `LocationDetailMapViewModel` на каждом chord'е, address и `isGeocoding` живут
  один full-screen-сеанс.
- Убрана обратная запись `cameraPosition = .region(...)` внутри
  `onMapCameraChange` — известный iOS 17/18 анти-паттерн: травит gesture-pipeline,
  subsequent callback'и приходят со stale-region.
- В тот же callback восстановлен пропущенный (в C38) вызов
  `viewModel.setViewport(halfSpanMeters:)` — POI-layer теперь корректно
  реагирует на zoom-changes без pan'а.
- `LiveGeocodingService.reverseGeocode` race'ит против 6s deadline через
  `withThrowingTaskGroup` — `CLGeocoder` больше не может молча зависнуть
  (симуляторный throttle / VPN-fail), на таймауте → `.networkUnavailable` +
  `cancelGeocode()`. Test: `LiveGeocodingServiceTimeoutTests`.

---

## Phase 4 — Charts

**Назначение:** аналитика по записям с фильтрами, графиками, каруселью периодов.

**Scope:**

- Фильтры: горизонтальный скролл тегов. Первый — Период (`DatePicker` sheet с правилами из `coffee.md`). Последующие — динамические (drinkType, country, city), удаляемые.
- Measure-переключатель: Spent / Cups / Liters.
- Group By: drinkType / country / city.
- Графики: Donut + Bar, переключаемые. Карусель prev/current/next period с правилами синхронизации Period ↔ Week/Month/Year (`14`/`84` дня — точно по букве `coffee.md`).
- Список под графиком — записи, сгруппированные по выбранному измерению.
- Empty state для пустого периода.
- Экспорт: CSV (Free), PDF-отчёт (Premium).

**Ключевые развилки и рекомендации:**

- Карусель → **`.scrollTargetBehavior(.paging)`** (iOS 17), "хвосты" соседних слайдов видны.
- Нормализация валют → **конвертация в `baseCurrencyCode`** + плашка про источник курсов.
- Bar/Donut → **общий контейнер** с `switch` по типу графика.
- Экспорт → **CSV для Free**, **PDF с визуалом для Premium**.

---

## Phase 5 — Calendar

**Назначение:** календарный обзор записей с навигацией, swipe-actions, добавлением через дату.

**Scope:**

- Кастомная сетка месяца, навигация стрелками + тап на заголовок месяца/года.
- Тап на заголовок → modal с двумя wheel-pickerами (как Apple Calendar).
- Ограничения навигации: нельзя в будущее (после текущего месяца), нельзя в прошлое до даты регистрации.
- Heatmap-визуал ячеек: opacity по количеству чашек дня + dot цвета любимого типа дня.
- Список записей выбранной даты, swipe → edit / delete (delete с подтверждением).
- "Add coffee" с pre-filled датой выбранного дня.
- Pull-to-refresh.

**Ключевые развилки и рекомендации:**

- Выбор месяца/года → **modal с двумя wheel-ами**.
- Heatmap → **двойное кодирование**: интенсивность (количество) + точка (любимый тип).
- Pull-to-refresh → **да**.

---

## Phase 6 — GeoMap

**Назначение:** карта мира с двумя режимами (Locations / Countries) и блоком статистики.

**Scope:**

- Режим Locations: точки записей с корректной кластеризацией через `MKClusterAnnotation`. Тап на кластер с N>1 → zoom + раскидывание. Тап на одиночную точку → детали записи.
- Режим Countries: подсветка стран, в которых пользователь пил кофе. Используем iOS 17 `Map { MapPolygon(...) }` вместо UIKit-моста с KVC. Тап на страну с записями → список напитков; на страну без записей → CTA "Add coffee" с pre-filled страной.
- StatsOverlay: total cups, городов, стран, любимый город. Раскрытие/скрытие по тапу. Кнопка "See full stats" → детальный экран.
- Кнопки +/- зума.
- Геоданные стран: Natural Earth Simplified 110m (~500 КБ), lazy load.
- ISO-lookup: статическая таблица в бандле (О(1), независима от локали).

**Ключевые развилки и рекомендации:**

- Кластеризация → **`MKClusterAnnotation`** (выкинуть rounding-кластеризатор).
- Карта стран → **iOS 17 Map + `MapPolygon`** (без KVC-хаков на `MKPolygon.title`).
- Геоданные → **Natural Earth 110m**, lazy.
- ISO-lookup → **статическая таблица**, не runtime-перебор регионов.

---

## Phase 7 — Settings

**Назначение:** настройки приложения, сгруппированные по смысловым блокам.

**Spec session закрыта 2026-05-20.** Архитектура: 5-й таб в `MainTabView` (gear), Apple-style mixed (Form + Sections, drill-down для сложного, inline для простого toggle/picker).

### Scope v1 (MEDIUM)

Включаем в v1 — то, что не требует новой backend/инфраструктуры:

- **Account section** (drill-down) — re-use `EditProfileSheet` поля inline (имя, страна, base currency, avatar если Storage разблокируется), Sign Out (переезжает из `AccountHeader`), Delete Account (Apple-required с iOS 14: re-auth → Firestore data cleanup → `Auth.deleteUser()`).
- **Appearance section** — Theme (system/light/dark, опционально 4-й вариант "warm/sepia") через `@AppStorage("appTheme")` + `.preferredColorScheme(_:)` на `RootView`. App icon picker — отложен.
- **Preferences section** — Base currency drill-down (re-use existing currency picker) + My Catalogs CRUD (Drinks/Sizes/Places — закрывает gap inline-creation в AddRecord без возможности удалить/переименовать). **Units toggle (ml/fl oz) — отложен индефинитно** (см. `docs/phase-status.md` → "Открытые решения"): `MeasurementFormatter(usage: .asProvided)` уже locale-локализует символ "ml"/"мл"/"ml" автоматически, текущее поведение покрывает 100% аудитории читаемо. Реальная польза toggle'а — только US (Starbucks Tall/Grande/Venti = 12/16/20 fl oz), это ~10% audience с awkward decimals на наших ml-buckets (3.4/8.5/11.8 fl oz vs 100/250/350 ml). Reintroduce — +1 средний C через `UnitSystem` enum + format-call-site migration, ноль архитектурных долгов сейчас.
- **Data section** — **dropped 2026-05-24.** Clear cache — на сегодня no-op (Firestore сам управляет своим offline-кэшем, image previews не существуют до Phase 9), удалили. Export CSV — feature остаётся (`ChartsCSVExporter` + `RecordsSheet` per-slice export уже работают с C50), но отдельная Settings-секция с одной строкой смотрелась бы странно — переехала одной строкой **"Export records as CSV (all)"** в About section (см. ниже). Roadmap: `Settings → About → Export records` запускает share sheet со **всеми** записями юзера; Charts остаётся для per-slice экспорта.
- **About section** — slim после C80: **Contact us** drill-down (`ContactUsView` v1 hero + 3 mailto categories + direct email), **Share app** (`ShareLink` на App Store URL). Privacy + Terms переехали в Settings footer (inline links под SF-Symbol hero + copyright). Version row тоже в footer (tap → drill-down `WhatsNewView`). Rate row removed (см. `app-review-prompt-contextual-trigger` debt — `requestReview` ждёт момент delight, не row tap). Export records as CSV row removed — Charts → RecordsSheet per-slice export сохраняется как актуальный сценарий.

**v1 НЕ включает (отложено):**

- **Notifications** — отдельной микро-фазой 7.5 / Phase 9: UNUserNotificationCenter daily reminder в v1, FCM/weekly summary позже.
- **Shortcuts/Siri** — отдельный C-чекпоинт после v1: App Intents + AppShortcutsProvider, "Add Coffee" intent.
- **App icon variants** — Phase 10 (paywall): нужны сами иконки (1 Free + 4 Premium).
- **Subscription section** — Phase 10.
- **Achievements full screen** — Phase 8 (отдельный экран, не Settings).

### Декомпозиция

| C | Что | Объём |
|---|-----|-------|
| **C73** | TabBar 5-tab + `SettingsTabView` каркас + `SettingsRouter` для drill-down + xcstrings shell + DEBUG section перенос | мелкий |
| **C74** | Account section + Sign Out перенос из AccountHeader + Delete Account flow (re-auth + cleanup) | средний |
| **C75** | Appearance: Theme picker + `@AppStorage` + `.preferredColorScheme` на RootView | мелкий |
| **C76** | Preferences: Base currency drill-down (re-use `CurrencyPickerSheet` body как push-destination) | мелкий |
| **C77** | My Catalogs CRUD (mid-scope vs phase-plan): hub view + 3 list views + shared edit sheet (drinks/places rename + delete; sizes delete-only — volume edit anti-feature). System catalog protection через data source split. | средний |
| ~~**C78**~~ | ~~Data: Export CSV (move from Charts) + Clear cache~~ — **dropped 2026-05-24** (см. описание Data section выше). Settings root теряет одну секцию; Export CSV переезжает строкой в About (C79). | — |
| **C79** | About: версия + drill-down What's New + 5 ссылок + ShareLink + StoreReviewController + **Export records as CSV** (re-use `ChartsCSVExporter.format(...)` → `UIActivityViewController` через imperative path как в `RecordsSheet.handleExportCSV`). Удаление placeholder Data-секции из `SettingsTabView` идёт тем же коммитом. | мелкий-средний |
| **C80** | Settings polish: footer (SF-Symbol hero + Coffee + version → What's New + Terms · Privacy + copyright) + Contact us drill-down (`ContactUsView` variant E) + About slim-down (Contact + Share only) + удаление Export records / Rate rows (новые debts: `app-review-prompt-contextual-trigger`, `app-icon-picker-phase10`). Сняты wiring `recordRepository` через MainTab/RootView, удалены `SettingsCSVExportService` + tests (5 тестов меньше). | мелкий |

**Итого:** 7 C-чекпоинтов (C73–C77, C79, C80; C78 dropped), ~1.0K LoC + тесты + l10n. Manual smoke pause после каждого.

### Free vs Premium split (Settings часть, закрыто 2026-05-20)

| Feature | Free | Premium |
|---------|------|---------|
| Theme (system/light/dark) | ✅ | ✅ |
| App icon (Phase 10) | 1 default | 4 |
| Notifications (Phase 7.5) | ✅ всё | ✅ всё |
| Export CSV | ✅ | ✅ |
| Export PDF / JSON | — | ✅ (отложено) |
| My Catalogs CRUD | ✅ unlimited | ✅ unlimited |
| Subscription (Phase 10) | "Upgrade" CTA | "Manage subscription" + restore |

Согласуется с D11 (CSV Free / PDF Premium).

### Ключевые архитектурные решения

- Структура → **grouped `Form` + `Section`** (Apple Settings.app).
- Drill-down для сложного, inline для простых toggle/picker — Apple mixed pattern.
- Siri → **App Intents (iOS 16+) + `AppShortcutsProvider`** (отдельный C после v1).
- EditProfileSheet остаётся (Home `AccountHeader` tap), Settings → Account drill-down открывает тот же sheet — **два эквивалентных entry point'а**, обновления через единый `UserProfileService`.

---

## Phase 8 — Achievements

**Назначение:** движок достижений, нотификации unlock-событий, полный экран All Achievements с прогрессом.

**Scope (Phase 8 v1):**

- Data-driven `Achievement` (struct, не enum) + отдельные evaluators. Pure-core готов с Phase 2 (`AchievementEvaluator` + 8 правил + 25+ unit-тестов).
- Правила из `coffee.md`: newcomer, любитель {drink}, экспериментатор, утренний кофе, постоянный кофеман (10 дней подряд), big spender, кофейный исследователь (10+ локаций), путешественник по кофе (3+ страны).
- **Tier (gold/silver/bronze) убран в C81** — все достижения равноценны, render order = `AchievementCatalog.entries` declaration order. **`unlockedAt` тоже убран** — детальный sheet больше не показывает дату получения, а unlock-detection в C85 сравнивает только set'ы id'ов.
- Per-id `AchievementProgress` API → progress bar + motivating "next-step" copy для locked badges (C82).
- Home strip — горизонтальный scroll **всех** N achievements (circular progress ring + lock badge для locked) + "View all" link → All Achievements full screen (2-col grid с inline title/description/progress, brand gradient для unlocked) (C83 + C84).
- `UnlockEventStore` (UserDefaults `Set<String>`) — детектит first-time unlock, триггерит full-screen `UnlockCelebrationView` (Apple Fitness style: bounce-in badge + confetti + sparkles + haptics + CTA, queue для multi-unlocks) (C85).
- Все 8 achievements **бесплатны** в Phase 8 v1; paywall для achievements — Phase 10. Coffee Passport (visited countries штампы) — отложен в Phase 8 v2 / Phase 9.

**Ключевые развилки и рекомендации:**

- Где считать → **на клиенте** через `AchievementEvaluator`. Cloud Function — позже, под "сравнение с другими".
- Тип данных → **`struct Achievement` + evaluators**, не enum.
- Прогресс → **прогресс-бар** ("5 из 10 дней подряд"), не "получено / не получено".
- Persistence → **`UserDefaults` (set of unlocked id strings)**, не Firestore. Достаточно для unlock-detection; миграция в Firestore — Phase 10 при появлении кросс-устройственного UX.

**Декомпозиция (Phase 8 v1):**

| C-checkpoint | Scope | Размер |
|---|---|---|
| **C81** ✅ | Tier + `unlockedAt` cleanup: drop `AchievementTier`, убрать `Achievement.unlockedAt` из публичного API + UI, обновить evaluator (sort by catalog order через `AchievementCatalog.renderIndex`), strip + sheet, тесты, l10n. | мелкий |
| **C82** ✅ | `AchievementProgress(id, current, target)` value type (computed `fraction / remaining / isUnlocked`) + `AchievementProgressEvaluator` (8 per-id helpers, sibling to `AchievementEvaluator`, share `convertToAnchor`) + parity test `progress.isUnlocked == evaluator.evaluate(...).contains(id)` для всех 8. `AchievementDetailSheet` rewritten: locked-branch с desaturated hero + linear `ProgressView(value: fraction)` + count line ("8 of 10") + per-id hint (5 ids interpolate `%lld remaining`, 3 single-sentence). Hint copy en (one/other) + ru (one/few/many/other) added. HomeView callsite пересобран. 24 unit-теста новых, full suite зелёная. | средний |
| **C83** ✅ | `AchievementStripView` rewrite — Apple Fitness "rings"-стайл horizontal scroll всех 8 catalog ids: unlocked = filled brand-primary circle, locked = progress ring (`Circle.trim` swept clockwise) + lock pip. Trailing "View all" chip (outline + chevron.right) → `.navigationDestination` push в `AllAchievementsView` (placeholder, C84 заменит body). `AchievementID` + `AchievementProgress` стали `Identifiable`. `HomeViewModel.progresses` рекомпьют синхронно с `achievements`. `AccountHeader` + `HomeView` callsites переписаны. L10n cleanup (5 dead → 4 new keys). 2 новых HomeViewModel-теста. | средний |
| **C84** ✅ + polish v1 ✅ + polish v2 ✅ | All Achievements full screen: replaced C83 placeholder body с 2-col `LazyVGrid` of `AchievementGridTile`. **Polish v1** (по user-фидбеку): (a) universal corner pip на strip — `medal.fill` (`brandAccent`) для unlocked, `lock.fill` для locked (та же 18pt disc-форма); (b) tile icon-chip backplate 40×40 (glass `Color.white.opacity(0.18)` для unlocked, `brandPrimary.opacity(0.08)` paper-tint для locked) + symbol foreground swap `brandAccent` → `textOnBrand` (auto-flips, фикс dark-mode contrast); (c) corner badge `checkmark.seal.fill` → `medal.fill` в `brandAccent` на маленьком `textOnBrand`-tinted disc; (d) **full sheet redesign**: hero zone 240pt full-bleed (unlocked = brand gradient + 5 static SF sparkles + 96pt gold medal disc на blurred halo + symbol в `textOnBrand` + status pill «Получено»; locked = flat `surfaceRaised` + 96pt circular progress ring вокруг symbol + status pill «X of Y») + body zone (1-line brand-voice description через 8 новых `achievement.X.sheet.description` ключей + один visual anchor: stat capsule для unlocked, новый `progressCard` с встроенным hint для locked, без дубля description). No bottom CTA (Add coffee лишний — есть на Home; Share отложен в Phase 10 как `achievement-share-deferred-phase10`). 11 новых l10n ключей. Tile description **не трогали** (lineLimit 3 + 188pt min, user попросил «никаких скачков»). **Polish v2** (cross-cutting fix + Settings, по двум user-issue'ам): (1) `MainAuthenticatedShell` private struct в `RootView.swift` с `@State`-cached `MainTabViewModels` + `.id(user.id)` invalidation на user change. Закрыл два debt'а одновременно — «empty Achievements page after theme change» (root cause: `RootView.body` re-eval'ы от `@AppStorage(AppTheme)` recreate'или все 4 main-tab VMs на каждый pass, deep-pushed views получали fresh empty progresses под уже pinned navigation title) и `reactive-base-currency-partial-fix-c68polishv1` (тот же root cause — profile mutation бросал свежий VM с `fxSnapshot = nil`). (2) Language row в Settings → Preferences — Apple HIG-compliant deeplink (`UIApplication.openSettingsURLString`) в iOS Settings → Coffee → Language с trailing autonym («English»/«Русский») + `arrow.up.right` external-link glyph + a11y hint. iOS auto-genные per-app language picker для multi-`*.lproj` resource'ов (мы шипуем `en` + `ru`). +2 l10n keys. | средний + polish v1 + polish v2 |
| **C85** ✅ | `UnlockEventStore` protocol + `UserDefaultsUnlockEventStore` (`@unchecked Sendable` final class, per-user `[String]` round-trip) + `InMemoryUnlockEventStore` (tests + previews); wired в `ServiceContainer`. `HomeViewModel`: новые public `celebrationQueue: [Achievement]` + `dismissCurrentCelebration()`; private `celebratedIDs` mirror'ит store, `didBootstrapCelebrations` latches на first records-emission, **`hasObservedRecords` gate** в `recompute()` skips celebration arm на FX-load-driven recomputes (без gate'а evaluator против пустых records latched bootstrap против wrong снепшота). State machine: bootstrap arm с **count-based heuristic** (`bootstrapSilentThreshold = 2`) — silent merge для 2+ unlocks (cross-device replay) vs queue для 0/1 (preserves brand-new user newcomer celebration); diff arm queues newly unlocked в catalog declaration order, persist'ит в store в той же pass. `UnlockCelebrationView` (~370 LoC) — full-bleed brand gradient + 14 deterministic SF particles (xorshift32 seeded by id.hashValue, `TimelineView(.animation)` drift), 140pt gold medal hero (recipe из detail sheet, scaled), spring entry, `.heavy + .success` haptics, `task(id:)` auto-dismiss 4s, full-width Capsule CTA. Параллельный `brandVoiceKey` switch reuses C84 polish v1 keys (compile error на новый id в обоих местах). Render hook — `.overlay { … .id(head.id) }` на `MainAuthenticatedShell` (под presented sheets, как Apple Fitness post-workout). User picks: CTA «Nice!» / «Здорово!», SF particles only (no emoji), shell-overlay render, headline «Achievement Unlocked!». +5 l10n keys, +12 store tests + 4 VM celebration tests, sibling `makeViewModelWithStore` helper не ломает 22 legacy call site'а. Build + tests green. | крупный |
| **C86** ✅ | Phase 8 polish + manual smoke checklist + Phase 8 wrap-up. **A1** — sticky-celebrated hero в `AchievementDetailSheet`: `HomeViewModel.celebratedIDs` exposed как `public private(set)`, sheet получил `wasCelebrated: Bool = false` + `private var isEarned: Bool { progress.isUnlocked || wasCelebrated }`, фикс'ит UX-противоречие для transient newcomer rule (через 31 день после регистрации `progress.isUnlocked` flips к false, но user уже видел celebration → store знает → sticky earned-state hero). HomeView synthesizes parameter-less `Achievement(id:, parameter: nil)` для stat capsule lookup'а когда badge выпал из live `viewModel.achievements`. Strip / grid остаются на `progress.isUnlocked` — newcomer естественно сваливается со strip как «outgrown starter cue» (по spec'у). **B** — single `GeometryReader` collapse в `UnlockCelebrationView.sparkleLayer` (раньше 14 nested readers per particle тикали 60 Hz, теперь один на root layer + caption через `sparkleParticle(_:elapsed:in:)`). **C** — `test_celebrationQueue_multiUnlockBurstFollowsCatalogOrder` в `HomeViewModelTests`: одна `repo.create(...)` пересекающая 2 threshold'а (5-й distinct drink + 3-я distinct country) queues `[.experimenter, .traveller]` в catalog order, оба ID persist'ятся в той же recompute pass. **`coffee.md` storytelling** не трогали — workflow rule запрещает без явной просьбы (отдельный пункт в Next steps). Manual smoke checklist в `phase-status.md` (VoiceOver, landscape, Dynamic Type, fresh install, sticky-newcomer flow). | мелкий |

**Итого Phase 8 v1:** ✅ 6 C-чекпоинтов закрыто (C81–C86), ~1.2K LoC + tests + l10n. Manual smoke pause после каждого. Phase 8 v2 (Coffee Passport, Cloud-Function "сравнение с другими") — отдельный спринт после Phase 9 release prep.

---

## Phase 9 — Release Prep

**Назначение:** подготовка к публикации на мировой рынок.

**Scope:**

- Локализация: en, ru, es, de, fr, it, pt-BR, ja (~80% App Store revenue).
- RTL: проектирование с `leadingPadding` сразу, ar/he — позже.
- App Store Connect: иконка, скриншоты (6 размеров × 8 языков), description, keywords (ASO).
- Privacy Manifest: декларация собираемых данных (location, user ID, purchase). Уже частично есть.
- Legal: Privacy Policy, Terms of Service на `geolocoffee.com` (Cloudflare Pages из папки `web/`), support-адрес через Cloudflare Email Routing.
- Регуляторы: GDPR (EU), CCPA (CA), KVKK (TR), LGPD (BR), PIPL (CN). Явное согласие на location и data export/delete.
- Analytics (C103c, решено 2026-11-30): GA4 + Crashlytics + выгрузка сырых событий в BigQuery + выгрузка Firestore в BigQuery + дашборд Looker Studio. Аналитика **связана с аккаунтом**: `Analytics.setUserID(<Firebase UID>)` (псевдоним, не имя/email) — политика конфиденциальности и анкета App Privacy («linked to user») правятся в том же C. Session replay (PostHog и аналоги) — **не делаем**. Подробности — § «Аналитика: источники и вопросы» ниже.
- Consent gate для EEA/UK: аналитика выключена (`setAnalyticsCollectionEnabled(false)`) до явного согласия, тумблер в Settings.
- Remote Config: feature flags (A/B paywall).
- Push: FCM для daily reminder + weekly summary.
- iPad: адаптивный UI (`NavigationSplitView`, адаптивные `Grid`).
- Widget: home-widget "Today's coffee".

**Ключевые развилки и рекомендации:**

- Analytics → **GA4 + Crashlytics + BigQuery export** (пересмотрено 2026-09-06). Изначально план называл TelemetryDeck ради отсутствия экрана согласия. Отвергнуто: владелец хочет максимум метрик — географию, когорты удержания, воронки, путь конкретного пользователя, — а намеренно анонимизированные инструменты на такие вопросы не отвечают. Согласие в EEA/UK нужно при любом небанальном инструменте, так что оно перестало быть разделяющим фактором; при равном условии GA4 выигрывает тем, что бесплатен, уже слинкован, кормит Crashlytics хлебными крошками, а выгрузка в BigQuery даёт сырые события построчно под произвольный SQL. Отдельно: география потребления берётся точнее из собственных Firestore-записей (город и страна каждого места), без вендора и без согласия.
- iPad → **адаптивный UI**, не отдельный layout.
- Apple Watch → **отложить** в v1.2.
- Widget → **home-widget** да, Live Activity — отложить.

---

### Аналитика: источники и вопросы (решено 2026-11-30)

| Источник | Чьи данные | На какие вопросы отвечает |
|---|---|---|
| Firebase Analytics (GA4), готовые отчёты | только согласившиеся (в EEA/UK) или не выключившие статистику; задержка до суток | новые и активные за день / неделю / месяц; возвраты через 1 / 7 / 30 дней; страна и город (по IP), язык, устройство, iOS, версия приложения; сессии и время в приложении и **на каждом экране** (ручные `screen_view` для SwiftUI); частота событий; воронки онбординг → первая запись → 10-я запись → апгрейд гостя → (позже) покупка |
| BigQuery, сырые события GA4 | те же | любой SQL: путь конкретного пользователя по UID, длительность сессий и перерывы, что делали перед уходом, когорты по дате установки / способу входа / стране |
| Firestore → BigQuery (расширение «Stream Firestore to BigQuery») | **все** пользователи, не зависит от согласия | сколько пользователей, гостей и аккаунтов, записей; напитки, размеры, типы мест, оценки, доля с фото; средняя цена по странам и городам в USD; записей в неделю на пользователя. В политике — пункт про обезличенную сводную статистику для улучшения продукта |
| Crashlytics | все | краши, crash-free users, по версиям и устройствам |
| App Store Connect → Analytics / Sales | все | показы, просмотры страницы, загрузки, конверсия страницы, источники (поиск, витрина, сайты), удаления; продажи, выплаты, позже подписки. Каналы продвижения — через ссылки на App Store с кампаниями (`ct=`) |

События C103c: `screen_view` (все табы, шиты, пуши), `record_added` (напиток, размер, цена в USD, бесплатно, фото, оценка, тип места, страна, источник: мастер / карта / календарь), `record_edited`, `record_deleted`, `achievement_unlocked`, `export_csv` / `export_pdf`, `tip_action`, шаги онбординга, `sign_up` / `login` (способ), `guest_upgraded`, `paywall_shown` (причина). User properties: способ входа, гость, число записей диапазоном, базовая валюта, своя страна. Не будет: точной геопозиции пользователей, поведения отказавшихся от сбора, записей экрана.

---

## Phase 10 — Monetization: «GeoLoCoffee Pro — весь мир»

**Назначение:** платная подписка вокруг того, что делает приложение уникальным — география, статистика, аналитика. Не продаём искусственные ограничения и не продаём то, что не про кофе-географию (кофеин, бюджет — вне концепции). Решено 2026-11-30.

> **Пересмотр 2026-12-01 — действует поверх всего раздела.** 1.0 выходит полностью бесплатной, без Pro и без покупок. Карта: «Места» (пины по всему миру) + «Страны» (закрашенные страны) — обе бесплатны навсегда. Режим «Моя страна» убран из 1.0 (круги городов почти не отличались от пинов); его код (склейка городов, перевод названий, лист города) оставлен для будущей детализации страны. Гео — суть продукта, закрывать его часть за оплату нельзя: без гео приложение превращается в обычный трекер. Что продавать в Pro, решаем **после выпуска 1.0 по статистике** (удержание, доля пользователей с записями за границей, интерес к ачивкам). Концепция ниже — гипотеза, а не план; пункты 1–2 «1.1» (режим «Страны» и города в Pro) отменены. Обсуждавшиеся направления: личный Pro (поездки, Passport, глубокая аналитика, постер) и сообщество по модели Strava — участие бесплатно, платная глубина (сравнения, индекс цен, рейтинги с фильтрами).

> **Пересмотр 2026-12-08 — сообщество становится ядром, действует поверх блока 2026-12-01 и концепции ниже.** Ориентир — Untappd (лента «X пьёт Y в Z») и Wi-Fi Map (профиль, очки, ранги, лента LIVE). Решения пользователя:
>
> - **Лента LIVE — главный двигатель роста.** Пост: ник, напиток, город, **кофейня**, фото, цена, оценка, отзыв. Показываем по максимуму; риск закономерностей («каждое утро там же») — на пользователе, у него есть выбор не делиться. Без задержки публикации и без автоскрытия типов мест.
> - **Согласие:** один раз — «Присоединиться к сообществу» (публичный профиль; GDPR ст. 25(2) запрещает публичность по умолчанию). Дальше переключатель «Поделиться в ленте» в мастере, по умолчанию включён; в посте можно скрыть отдельные поля. Заметки дневника всегда личные, отзыв для ленты — отдельное поле.
> - **Публичный профиль:** ник (не имя из Apple / Google), аватар, страна, «с 2026», достижения, счётчики (чашки, страны, города, места), позже очки и ранги. Без переписки — реакция «Cheers» без текста.
> - **Модерация обязательна** (App Review 1.2): автоматическая проверка фото до публикации (Cloud Vision SafeSearch или LLM), фильтр текстов, «Пожаловаться» / «Заблокировать», автоскрытие после N жалоб, ручной разбор очереди.
> - **Страницы кофеен:** собираются из публичных постов по идентификатору места Apple Maps (`MKMapItem.identifier`, сохраняется с 1.0 — C134): фото, средняя оценка, цены, «что здесь заказывают», поиск и «рядом». Дальше — кофейный путеводитель и B2B (кофейня подтверждает страницу, продвижение, реклама) при большой аудитории.
> - **Техника:** правила per-user не меняются; публичный пост — отдельная копия (документ ленты + уменьшенное фото в публичной папке), создаётся и удаляется Cloud Function вместе с записью / аккаунтом. Режим ленты адаптивный: «LIVE» при высокой частоте постов, «Сегодня» при низкой.
>
> **Порядок релизов (заменяет «Фичи по релизам» ниже):** 1.0 бесплатно → **1.1 сообщество** (профиль, лента, Cheers, модерация; бесплатно) → **1.2 кофейни + Pro** (страницы кофеен, StoreKit, личный Pro: поездки, Passport, итоги года, глубокая аналитика; Pro-глубина кофеен: фильтры, «рядом», подборки) → **1.3 очки, ранги, рейтинги** (очки за разнообразие: страна > город > место, чашки с дневным лимитом; редкость достижений; сводная статистика и индекс цен — когда срезы наберут ≥ 10 человек) → **дальше B2B кофеен**. Порядок 1.1 / 1.2 пересмотреть по метрикам первых 1–2 месяцев после выпуска.

> **Решения 2026-12-14 — действуют поверх блока 2026-12-08.** Подписок на людей нет: любители кофе друг другу не друзья, лента общая. Комментариев нет, только Cheers. Фильтров ленты в 1.1 нет. Цены Pro обсуждаем, когда делаем Pro. Принцип раздела Free / Pro: **всё, что наполняет сообщество, — бесплатно** (профиль, публикация, лента, Cheers, профили других, базовая страница кофейни, очки и рейтинги); **Pro — глубина, удобство и личное** (фильтры ленты, «рядом» и «Хочу попробовать» для кофеен, сравнения с сообществом, поездки, Passport, итоги года, глубокая аналитика, 10 фото, значок Pro без влияния на ленту и очки). Не делаем: укороченную ленту для Free, поднятие постов Pro, закрытые мелочи вроде «кто поставил Cheers».

> **Решения 2026-12-15 — Главная, публичный профиль, Pro.**
> - **Главная — вариант Б.** Полоса достижений уходит из шапки. Шапка закреплена как сейчас и делится на две кнопки: строка аккаунта (→ настройки аккаунта) и строка «🏅🥇✈️ Достижения N из M ━━░ ›» (3 последних значка 24 pt, счётчик, полоска прогресса, точка «новое», → экран достижений). Под шапкой одна прокрутка: лента, ниже плитки статистики. Причина: достижения и инсайты путались (оба — ряды плиток, оба «открываются» после N чашек). Правило: ожидание «выпей ещё» только у достижений; у статистики нет замков, при малом количестве данных карточек просто меньше.
> - **Лента на Главной называется «Сейчас пьют».** Бейдж «Недавно» убираем, LIVE (красная точка) — только когда лента живая. Высота — ровно на 3 строки, новые посты въезжают внутри рамки. Время постов («5 мин назад») должно обновляться само (раз в минуту) и при pull-to-refresh — сейчас не обновляется.
> - **Статистика на Главной называется «Мой кофейный портрет».** Экран «Все достижения» пока не меняем — пользователь продумает его отдельно.
> - **Адрес места в посте (решено 2026-12-15):** показываем всегда — и кофейню из Карт, и адрес метки; участник принимает риск при включении «Делиться в ленте». Координаты и заметки не уходят. «Общее с вами» убрано до лучшей идеи.
- **Публичный профиль — вся статистика (решено 2026-12-15, поздно):** цифры и строки профиля считаются сервером по **всем** записям участника, не только по ленте; согласие одной фразой при включении «Делиться в ленте». Пустое «Общее» не показываем. В Настройках отдельный раздел «Лента». Cheers → «Хочу попробовать» (решено): закладка в шторке поста, личный список на Главной, счётчик у автора; на Карте не показываем.
- **Публичный профиль (C143) — показатели, не посты.** Цифры: чашки · страны · города (кофейни не показываем: это и аэропорт, и дом). Строки: «Чаще всего пьёт» (свои напитки тоже, как есть), «Чаще всего в» (город), средняя оценка, «Обычно пьёт» (утро/день/вечер; на сервере нужен час по местному времени записи), «Лучшая чашка» (последняя с высшей оценкой: напиток · кофейня, город; нажатие открывает кофейню в Картах, с 1.2 — страницу кофейни). Блок «Общее» (кофейни, города, страны, напиток, время — компактно, считается на телефоне по своим записям; одна строка значков под заголовком «Общее с вами»: ☕ кофейня · 📍 город · 🇬🇪 страны · напиток · время, без глаголов; если общего нет — «Общего пока нет · Новое для вас: 🥛 Раф · 🇬🇪 Грузия»). «Получено cheers: N» с тем же значком, что на кнопке под постом, плюс разовая подсказка TipKit при первом заходе в профиль («Cheers — так в ленте отмечают понравившуюся чашку»). Последних постов в профиле нет. Деньги в профиле не показываем.
> - **Cheers:** автор видит в шторке своего поста, кто поставил cheers; бесплатно. В Terms — строка об этом.
> - **Свой публичный профиль** («Как вас видят») открывается нажатием на своё имя в ленте.
> - **Pro (строим в 1.2, сейчас только место в дизайне):** раздел «Вы и сообщество» во вкладке «Аналитика» — место в распределении («стран больше, чем у 80%», «пьёте раньше 70%»), индекс цен («ваш эспрессо в Берлине дешевле, чем у 65%»); подробное сравнение бок о бок в чужом профиле («Сравнить подробнее»); одна плитка-тизер в статистике на Главной. Срезы — только при ≥ 10 людях. Бесплатно навсегда: профили других, «Общее», cheers и кто их поставил, своя статистика.

> **Решения 2026-12-15 (поздние) — новая Главная, заменяют «вариант Б» выше.**
> - **Один фон, блок = карточка, заголовок внутри карточки одним стилем, справа › или LIVE.** Закреплённой полосы аккаунта нет — всё прокручивается. «Добавить кофе» остаётся закреплённой кнопкой (это действие, а не блок). Причина: сейчас 4 разных способа отделять блоки, экран «слипается».
> - **Верхний ряд — равные окна:** «Профиль» (аватар 44–48 pt, имя, флаг и страна; без слова «Профиль», › в правом верхнем углу) · «Награды» (2×2: 3 последних полученных и 1 ближайший с кольцом прогресса, «5 из 8», точка «новое») · «Cheers» (сколько получено; по нажатию — кто). В 1.3 рейтинг становится отдельным окном («#291 в Германии · #8 812 в мире»), не в профиле. Пока окна помещаются — делят ширину поровну; когда их больше трёх или включён крупный шрифт — горизонтальная лента с привязкой, видно ~2,6 окна, следующее заметно обрезано справа (как у Wi-Fi Map).
> - **«Достижения» переименовываются в «Награды»** везде; экран коллекции пока не меняется.
> - **«Сейчас пьют»:** ровно 3 записи по две строки (имя, флаг, «Вы» / напиток · кофейня, город · время), «Вся лента ›».
> - **«Мой кофейный портрет»:** карточка с плитками в две строки (подпись + крупное значение); пояснение уходит в шторку.
> - **Pro — не отдельным блоком внизу и без «Настроить Главную»:** в шапке карточки портрета переключатель «Я | Среди всех». Без Pro — 2–3 настоящих сравнения и замок на остальном; срез < 10 людей — «Нужно больше участников». Делается в 1.2.
> - **Очков в смысле отдельной валюты не делаем;** основа рейтинга (страны, города, чашки) — решим в 1.3.
> - **Профиль:** при регистрации только имя (≤ 30 символов, ограничение и в правилах); фамилию не спрашиваем, сохранённые не удаляем (подтверждено 2026-12-15: и при сохранении аккаунта не очищаем, поля фамилии нигде нет); в ленте «Имя Ф.» у кого фамилия есть, иначе «Имя». На экране аккаунта — строка входа: почта и способ («Вход через Apple (почта скрыта)» для relay-адреса), у гостя нет.
> - **Порядок:** C142 Cheers → новая Главная → имя и почта → (1.2) «Я | Среди всех».

### План 1.1 — сообщество (составлен 2026-12-14)

**Что получает пользователь:** карточка «LIVE · Кофе мира» на Главной и экран «Вся лента» — общий поток постов «Андрей П. пьёт латте в «Кофейне», Тбилиси»: фото, цена, оценка, время; пост открывается целиком; Cheers; имя открывает публичный профиль. Делиться — по умолчанию после одного вопроса (см. ниже). У любого поста — «Пожаловаться» и «Скрыть автора».

**Решения по умолчанию (меняются по слову пользователя):**
- **Гости не вступают в сообщество** — нужен аккаунт (Apple / Google / почта). Гость видит ленту и приглашение «Создайте аккаунт, чтобы публиковать». Защита от спама и требование модерации Apple.
- **Жалобы гостей:** кнопка есть у всех (App Review 1.2 — гость видит контент), но жалобы гостей не идут в счётчик автоскрытия, только в очередь ручного разбора.
- **Новой вкладки нет** (решено 2026-12-14, образец — Wi-Fi Map). Лента живёт на Главной и в отдельном экране, Настройки остаются на месте. Весь UI — в существующей дизайн-системе (`AppSpacing`, `appCard`, `HomeInsightTile`, цвета и шрифты приложения), никаких новых стилей без нужды.
- **Ника нет** (решено 2026-12-14): подписок, упоминаний и поиска людей нет, а уникальный идентификатор нужен только для них. В ленте имя из профиля в коротком виде — «Андрей П.» (`CommunityDisplayName`; полная фамилия на сервер не уходит), плюс аватар и флаг. Имена не уникальны. Имя и аватар меняются в обычном профиле, публичный профиль обновляется сам. Если понадобятся упоминания — ник добавим позже необязательным полем.
- **Делиться — по умолчанию, спрашиваем один раз** (решено 2026-12-14). Молча включать публикацию нельзя (GDPR ст. 25(2), Planet49 — заранее включённая галочка не согласие; Apple 5.1.1), поэтому: один экран при первом запуске 1.1 (новым пользователям — шагом регистрации рядом с согласием на статистику) с превью «так вас увидят», большой кнопкой «Делиться» и маленькой «Не сейчас». После «Делиться» каждая новая запись публикуется автоматически; в мастере записи ничего не добавляется. В Настройках — «Делиться в ленте»: включение подтверждается всплывашкой «Все ваши новые записи будут попадать в ленту…», выключение — «Профиль и посты исчезнут из ленты». Отдельного управления постом в карточке записи нет; в Настройках — «Убрать мои посты из ленты» (все текущие посты, публикация новых продолжается). «Не сейчас» больше не всплывает — остаётся приглашение в карточке LIVE и переключатель в Настройках. Гостю экран не показывается (нужен аккаунт); после привязки аккаунта — показывается.
- **Публикуются только новые записи** после вступления; старые можно опубликовать вручную из карточки записи (кнопка «Поделиться в ленте»). Массовой публикации истории нет.
- **Пост редактируется и удаляется вместе с записью**; «Убрать из ленты» в карточке записи снимает пост, запись остаётся.
- **Режим ленты:** «LIVE» (новые сверху, живое обновление) — пока постов мало, это же и «Сегодня»: показываем последние 50 и «ранее».
- **Автоскрытие:** пост скрывается после 3 жалоб от разных людей до ручного разбора; автор, набравший 3 скрытых поста, не может публиковать до разбора.

**Интерфейс ленты (решено 2026-12-14):**
- **Карточка на Главной** — второй блок: главная личная плитка → карточка ленты → остальные инсайты. Три последних поста, слушатель Firestore `limit(3)` только пока Главная на экране. Новый пост въезжает сверху, нижний уходит; пачка показывается по одному не чаще раза в 3 с; при «Уменьшении движения» — плавное появление. Точка LIVE пульсирует, только если последний пост моложе 15 минут, иначе заголовок «Недавно» без точки. Внизу «Вся лента ›»; для не-участника — приглашение «Поделитесь своим кофе — присоединиться», для гостя — «Создайте аккаунт, чтобы публиковать».
- **Строка поста:** аватар, имя («Андрей П.») с флагом, «напиток · кофейня, город · время», справа миниатюра фото (если есть). Нажатие на имя или аватар — профиль, на строку — пост.
- **«Вся лента»** — push-экран, подгрузка по 30. Пока пользователь листает, новые посты не вставляются: сверху кнопка «↑ N новых». В 1.3 экран получает сегменты рейтингов («Локальная / Глобальная / LIVE»).
- **Пост** — шторка (medium / large): фото с пролистыванием, автор, напиток и размер, оценка, цена в валюте поста и «≈» в базовой валюте смотрящего, кофейня и город (в 1.2 — переход на страницу кофейни), Cheers, меню «…»: «Пожаловаться», «Скрыть автора»; на своём посте — «Убрать из ленты».
- **Из чего собираем (дизайн-система приложения):** карточка — `appCard()`; заголовок — как у «Инсайтов» (`.app.title3` semibold); строка поста — по образцу `ChartsRecordRow` (`.app.subheadline` medium + `.app.footnote` `textSecondary`, круг 32 pt, `AppSpacing.md`); аватар — `ProfileAvatarView`; «LIVE» — `AppBadge`; шторка поста — по образцу `RecordDetailSheet`; пустое состояние — `EmptyState`; цвета, радиусы, тени — только `Color.app`, `AppShape`, `AppShadow`.

**Архитектура:**
- Firestore: `publicProfiles/{uid}` (короткое имя, аватар, страна, «с …», достижения, счётчики), `feed/{postID}` (копия публичных полей записи + автор + `cheersCount` + `status`), `feed/{postID}/cheers/{uid}`, `reports/{id}`, `users/{uid}/blocks/{otherUID}`.
- Пост создаёт **Cloud Function** `syncFeedPost` на запись в `users/{uid}/records/{id}`: проверяет, что автор в сообществе и у записи `share.enabled`, гоняет фото через Cloud Vision SafeSearch, кладёт уменьшенную копию в публичную папку Storage `feed/{postID}.jpg`, пишет `feed/{postID}`. Изменение и удаление записи — так же. Клиент в `feed` не пишет вовсе.
- Счётчики профиля (чашки, страны, города, места) пересчитывает та же функция — с 1.3 на них строятся очки, клиенту доверять нельзя. Достижения пишет клиент (они считаются на устройстве).
- Cheers: клиент пишет `feed/{postID}/cheers/{uid}` (правила: только свой uid), функция ведёт `cheersCount`.
- Жалобы: клиент создаёт `reports/{id}`, функция считает и скрывает; очередь — в консоли Firestore, позже простая админка на сайте.
- Каскады: удаление аккаунта и «Выйти из сообщества» стирают профиль, посты, Cheers и публичные фото.
- Тесты правил — эмулятор Firestore (нужна Java: `brew install openjdk`), тесты функций — jest, как сейчас.

**Чекпоинты:**

| C | Что | Готово, когда |
|---|---|---|
| **C136** | Модель данных и правила: `publicProfiles`, `feed`, `cheers`, `reports`, `blocks`, публичная папка Storage; поле `share` у записи (`enabled`, `review`, `hidePrice`, `hidePhotos`) | правила задеплоены, тесты правил на эмуляторе зелёные |
| **C137** | Домен и сервисы на Swift: `CommunityProfile`, `FeedPost`, короткое имя (`CommunityDisplayName`), `CommunityService` / `FeedService` (Firestore) + моки | юнит-тесты |
| **C138** | Согласие делиться: экран «Делиться в ленте» (превью «так вас увидят», что станет публичным, правила сообщества, ссылка на Terms; «Делиться» / «Не сейчас») при первом запуске 1.1, шагом регистрации и после привязки гостя; переключатель «Делиться в ленте» в Настройках (вкл — вступление, выкл — выход); синхронизация имени, аватара, страны и ачивок в публичный профиль | вступление и выход работают на симуляторе, тесты VM |
| **C139** | Без новых элементов в мастере и в карточке записи (решено 2026-12-14). Что публиковать, решает сервер: запись участника, созданная после вступления и после последнего «Убрать мои посты»; поле `share` приложение не пишет. В Настройках под «Делиться в ленте» — «Убрать мои посты из ленты» (с подтверждением): клиент пишет `postsClearedAt` (правила: только время запроса), публикация новых продолжается | тесты VM, тесты правил |
| **C140** | Функции `syncFeedPost` (запись → пост `feed/{uid}_{recordID}`: создание, изменение, удаление; фото копируются в `feed/` со своим токеном, каждое проходит SafeSearch — подозрительное или непроверенное не публикуется; только фото этой самой записи; заметки, адрес и координаты не копируются; счётчики профиля) и `syncAuthorPosts` (выход — удалить все посты; `postsClearedAt` — удалить посты до метки; новое имя / аватар / страна — переписать на всех постах). Удаление аккаунта удаляет публичный профиль | jest + ручная проверка после деплоя |
| **C141** | Лента: карточка LIVE на Главной (анимация, честный LIVE), экран «Вся лента» с подгрузкой и «↑ N новых», шторка поста, пустое состояние и приглашения | ручная проверка, тесты VM |
| **C142** | Cheers: кнопка, анимация, счётчик (функция) | тесты VM + jest |
| **C143** | Публичный профиль по решениям 2026-12-15: цифры, «Чаще всего…», «Лучшая чашка», «Общее», cheers; свой профиль «Как вас видят»; поля статистики в функции | jest + ручная проверка |
| **C144** | «Пожаловаться» (причины) и «Скрыть автора»; функция автоскрытия; фильтр блокировок в ленте | jest + тесты VM |
| **C145** | Каскады: удаление аккаунта, выход из сообщества, удаление гостей — чистят публичные данные | jest |
| **C146** | Юридическое и аналитика: Terms (раздел о пользовательском контенте, нулевая терпимость), политика (публичный профиль, ленты, Vision), `PrivacyInfo`, App Privacy, события `community_joined`, `post_shared`, `cheers_given`, `post_reported` | сайт задеплоен |
| **C146a** | Уведомления (решено 2026-12-16). Пуш «Хотят попробовать вашу чашку» (FCM: ключ APNs делает владелец в Apple Developer и загружает в Firebase; `aps-environment`, токены в `users/{uid}/devices`, отправка из `syncCheers`, не чаще раза в N минут на автора). Ежедневное напоминание записать кофе **не делаем** (решено 2026-12-16: быстро надоедает, и люди выключают уведомления совсем); сводка недели — позже, по желанию. Разрешение спрашиваем в момент нужды (первый пост в ленте), шаг в мастере вернуть только если тексты совпадут с тем, что приходит (`PermissionsFlowViewModel.asksAboutNotificationsByDefault`). | тесты + проверка на устройстве |
| **C147** | Наполнение и проверка: TestFlight 1.1 с друзьями, заметка для проверяющего (демо-аккаунт в сообществе, как пожаловаться) | ≥ 30 постов от ≥ 5 человек, без критичных багов |

Оценка: 12 C, порядок строгий до C141, C142–C144 можно переставлять. Страницы кофеен — 1.2 (идентификатор места уже пишется с C134, посты хранят `mapItemID`, поэтому страницы соберутся из уже накопленных постов).

### Концепция

- **Free — «твоя страна».** Записи без лимита, вся личная аналитика в базовом виде, Календарь, ачивки, карта: пины по всему миру + режим «Моя страна» с городами (`UserProfile.countryCode`), базовая общая статистика сообщества (с 1.2), до 3 фото на запись.
- **Pro — «весь мир».** Режим «Страны» (карта мира с закрашенными странами и статистикой по ним) и детализация по городам в любой стране, поездки, Coffee Passport, цели путешественника, глубокая аналитика, полные итоги года; с 1.2–1.3 — место в распределении цен сообщества, рейтинги, профили других. Довеском: до 10 фото на запись. Свои справочники и PDF-отчёты бесплатны для всех (решено 2026-11-30: в 1.0 они открыты, отнимать нельзя).
- **Кто платит:** в основном путешественники. Момент покупки — поездка за границу: человек уже привык к карте своей страны, и записи за границей хочется увидеть на карте мира.

### Фичи по релизам

**1.1 — Pro для одного пользователя (без зависимости от размера базы):**

1. **Режим «Страны» в Pro.** Решено 2026-11-30: режим «Пины» остаётся бесплатным и глобальным — это основное обещание продукта («твой кофе на карте»), прятать зарубежные точки = «данные в заложниках». Pro продаёт не точки, а агрегаты поверх них: закрашенные страны, «12 из 195», статистика по стране. В 1.0 режима «Страны» нет вовсе (карта: «Пины» + «Моя страна»), в 1.1 он возвращается как Pro — у пользователей 1.0 ничего не отнимается. Тизер в 1.1: на карте при наличии зарубежных пинов — плашка «5 стран и 41 чашка за границей — посмотри свои путешествия в Pro». Своя страна меняется в профиле (переезд), одновременно открыта одна.
2. **Города.** Внутри страны — круги по числу чашек (не полигоны: тяжело и нет данных), «исследовано N городов». В своей стране — Free уже в 1.0 (режим «Моя страна»), в остальных — Pro.
3. **Поездки (автоматически).** Подряд идущие записи вне своей страны = поездка: «Италия, 12–19 мая: 14 чашек, 6 городов, €52, лучший кофе — Неаполь». Сводка + карточка для шаринга (`ImageRenderer` + `ShareLink`).
4. **Coffee Passport.** Страны-штампы с датой первой чашки, города внутри (закрывает `coffee-passport-feature`, `i9-passport-tile-placeholder`).
5. **Цели путешественника.** «Кофе в 10 странах», «20 городов Италии», «все столицы ЕС» — поверх существующей системы ачивок.
6. **Глубокая аналитика.** Любимые кафе и возвраты, средний чек по городу, страна против страны, произвольные периоды и комбинированные фильтры (страна + напиток + период).
7. **Итоги года с географией.** «В 2027-м — 7 стран, 23 города». Free — короткая версия, Pro — полная с картой.
8. **Довесок:** до 10 фото на запись (гейт уже есть в `EntitlementsService`). Справочники и PDF в Pro не входят.

**1.2 — статистика сообщества** (запускать, когда активных пользователей несколько тысяч):

- Free: базовые агрегаты — сколько чашек в стране / городе, самый популярный напиток.
- Pro: «твой латте дешевле, чем у 80% в Риме», распределения цен, «ты против города».
- Побочный продукт — **Coffee Price Index** по странам и городам (как индекс Биг-Мака): повод для статей и постов, бесплатный маркетинг.

**1.3 — рейтинги и публичные профили** (opt-in):

- Топ-10 / топ-100 по городу и стране (самый дешёвый / дорогой латте, больше всего стран и т. п.).
- Профиль другого пользователя: страны, города, чашки всего, любимый напиток, потрачено, ачивки. Без заметок и фото.
- **Размер ленты (решено 2026-12-16).** Сейчас «Вся лента» листается без конца (страницы по 30, курсор), а посты и их фото в `feed/` хранятся вечно. Чтение одной страницы не зависит от размера ленты, растут хранилище и память при очень глубокой прокрутке. В 1.3, вместе с сегментами «Локальная / Глобальная / LIVE»:
  - глубина «Всей ленты» — до ~300 постов или 30 дней, внизу «Это все свежие записи»;
  - посты старше ~90 дней уходят из ленты вместе с копиями фото (Firestore TTL на `feed/{postID}` по сроку + функция, удаляющая фото и пересчитывающая статистику профиля). Записи у авторов остаются; отметки «Хочу попробовать» у сохранивших показываются строкой «Запись больше не в ленте».
  - Числа — подобрать по метрикам; до ~1000 активных пользователей не срочно.

### Подводные камни

- **«Отняли бесплатное».** Закрывать в 1.1 то, что было бесплатным в 1.0, нельзя. Поэтому режим «Страны» в 1.0 не выпускается, а «Пины» и «Моя страна» остаются бесплатными навсегда — grandfathering не нужен. Если всё же что-то из 1.0 уйдёт в Pro — grandfathering по `UserProfile.createdAt`. Не делать экран с замком без возможности купить (риск отказа по 2.1).
- **Данные в заложниках.** Никогда не блокировать запись и доступ к своим записям; закрыта только визуализация мира и надстройки.
- **Холодный старт сообщества.** При малой базе агрегаты пустые («1 человек — это ты»). Поэтому 1.2 — только после набора базы; до тех пор фича не анонсируется.
- **Приватность агрегатов.** Порог k-анонимности: город / страна показываются при данных минимум от 10 разных пользователей. Сводная статистика — в политике конфиденциальности.
- **UGC и правило 1.2 App Review.** Публичные профили (имя, аватар) — пользовательский контент: обязательны «Пожаловаться», «Заблокировать», модерация, пункт в Terms про недопустимый контент. Публичность выключена по умолчанию.
- **Накрутки.** Цены-выбросы (латте за $500 или $0.01) отсекаются относительно медианы по городу; в рейтингах не учитываются свежие аккаунты и записи «Бесплатно».
- **Техника сообщества.** Клиент не читает чужие записи (Firestore rules per-user). Агрегаты считают Cloud Functions на запись записи (документы по стране / городу / напитку / распределению цен) + плановые задачи для рейтингов. Оценка 6–8 C, расходы небольшие.
- **Своя страна** — из `UserProfile.countryCode`; при смене — пересчёт, что считается «за границей». Злоупотребление сменой страны не страшно: открыта всегда одна.
- **Россия.** Оплата в App Store российскими картами недоступна с 2022 года: русскоязычная аудитория монетизируется заметно хуже.

### Покупки и цены

- **StoreKit 2 + `SubscriptionStoreView`** (системный экран покупки: «Восстановить», тексты автопродления и пробного периода — от Apple). RevenueCat — не на старте. `EntitlementsService` получает StoreKit-реализацию, вызывающий код не меняется.
- **Цены (ориентир):** год $19.99 с пробным периодом 7 дней (основной план), навсегда $59.99, месяц $3.99 как якорь. По модели разница с более дешёвым набором ($14.99 / $39.99 / $2.99) — 10–15% в пользу этих цен; проверить реакцию по данным.
- **App Store Small Business Program** — вступить до первой продажи (комиссия 15% вместо 30% в первый год подписки). У ИП в Грузии статус малого бизнеса (1% с оборота до 500 000 GEL в год) уже оформлен.
- Документы: Terms — раздел про подписку и отмену, ссылка на стандартное пользовательское соглашение Apple; политика — покупки и сводная статистика.
- Финансовая модель — канвас `premium-financial-model` (сценарии, сегмент путешественников, релизы 1.1–1.3).

---

## Кросс-фазные зависимости

Эти решения принимаются один раз и затрагивают много фаз. Их нельзя откладывать "на потом" без серьёзной переделки.

| Решение | Принято в | Затрагивает |
|---|---|---|
| ISO-коды для Place | Phase 0 | Phase 4 (фильтры), Phase 6 (GeoMap), Phase 8 (achievement "путешественник") |
| Базовая валюта + конвертация | Phase 0 | Phase 2 (expenses), Phase 4 (Spent), Phase 6 (GeoStats), Phase 7 (export), Phase 8 (big spender) |
| Дизайн-токены + DrinkType-цвета | Phase 0 | Phase 2, 3, 4, 5, 8 (везде, где рисуем чашку или сектор) |
| Локализация | Phase 0/9 | Каждая строка в каждом View |
| Firebase UID как identity | Phase 0 | Все запросы к Firestore + Security Rules |
| Free/Premium split | Phase 0/10 | Бейджи и заглушки во всех экранах Phase 2–8 |
| Analytics events схема | Phase 0 | Вставляются по ходу во все фазы, не в конце |

## Free vs Pro split (решено 2026-11-30)

| Feature | Free | Pro |
|---|---|---|
| Добавление записей (в том числе за границей) | ∞ | ∞ |
| Главная, Календарь, ачивки | да | да |
| Личная аналитика (графики, группировки) | вся история, базовые срезы | + сравнение периодов, комбинированные фильтры, места и возвраты, страна против страны |
| Карта | «Места» по всему миру + «Страны» (с 2026-12-01 обе бесплатны навсегда) | надстройки решаются после 1.0 |
| Поездки, Coffee Passport, цели путешественника | — | да |
| Итоги года | короткие | полные, с картой |
| Сообщество (с 1.1): профиль, публикация, лента, Cheers, профили других | да | да + значок Pro |
| Фильтры ленты | — (в 1.1 нет ни у кого) | да, с 1.2 |
| Страницы кофеен (с 1.2) | базовая: фото, оценка, цены, что заказывают | + «рядом», «Хочу попробовать», подборки |
| Статистика сообщества (с 1.3) | базовые агрегаты | место в распределении цен, «ты против города» |
| Очки, ранги, рейтинги (с 1.3) | да | да (не покупаются) |
| Фото на запись | 3 | 10 |
| Свои напитки / размеры / места | 30 / 15 / 15 (защитный лимит, одинаковый для всех) | так же |
| Экспорт | CSV и PDF | + PDF о поездке |
Цены (ориентир, обсуждаем при разработке Pro): $3.99 в месяц, $19.99 в год с пробным периодом 7 дней, $59.99 навсегда.

## Финансовые ориентиры

Полная модель — канвас `premium-financial-model` (помесячно на 24 месяца от запуска 1.0, переключатели сценария, доли путешественников, цен, доли платёжеспособной аудитории и налога).

**Расходы:** Apple Developer $99 в год; домен ~$15 в год; Firebase ~$0 до ~1000 активных в месяц, дальше ~$0.01 за активного (фото) + небольшие расходы на агрегаты сообщества с 1.2. Комиссия Apple 15% (Small Business Program), удержание 30% с продаж в США (W-8BEN без соглашения), налог ИП 1%.

**Ключевой вывод:** доход определяется числом установок, а не ценой. Без платного продвижения реалистичен базовый сценарий (сотни установок в месяц) — приложение окупает себя и даёт небольшой доход; выход на тысячи долларов в месяц требует продвижения и локализации на языки с высоким средним чеком (de, ja, fr).

---

## История изменений

- **2026-04-26** — документ создан. Карта зафиксирована из совместного обсуждения с пользователем (Этап A).
- **2026-11-30** — Phase 9: решения по аналитике (связь с UID, источники, без session replay). Phase 10 переписана: концепция «Pro — весь мир» (своя страна бесплатно, мир / поездки / паспорт / глубокая аналитика в Pro, сообщество в 1.2–1.3), подводные камни, StoreKit 2, цены, Small Business Program; split Free/Pro и финансовые ориентиры обновлены.
- **2026-12-08** — Phase 10: сообщество — ядро (лента LIVE с кофейней, публичный профиль по согласию, модерация, страницы кофеен по `MKMapItem.identifier`); порядок 1.1 сообщество → 1.2 кофейни + Pro → 1.3 очки и рейтинги → B2B.
- **2026-12-14** — Phase 10: без подписок, комментариев и фильтров в 1.1; принцип Free / Pro «наполнение бесплатно, глубина в Pro»; подробный план 1.1 (C136–C147).
- **2026-12-01** — Phase 10 пересмотрена: 1.0 бесплатна целиком, карта «Места» + «Страны» бесплатно навсегда, «Моя страна» убрана; содержимое Pro решается по статистике после выпуска.
