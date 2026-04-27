# Phase Status — где мы сейчас

> Живой документ. Обновляется в конце каждой сессии. Стабильная карта фаз — в [phase-plan.md](phase-plan.md). Product spec — в [coffee.md](../coffee.md). Legacy MVVM-код по фазам — в [legacy-reference.md](legacy-reference.md).

**Дата последнего обновления:** 2026-04-27.

## Где мы сейчас

Phase 0 (Foundation) и Phase 1 (Onboarding & Auth) закрыты. Phase 2 (Home) закрыта по букве, остался только блокированный C29 (Firestore rules tests на Java). Phase 3 — в работе по cheapest-first порядку: C30 (rating + note), C31 (numpad + searchable currency) и C32 (custom drink types) закрыты.

**Идёт сейчас:** подготовка к C33 — Custom drink sizes.

## Снимок по фазам

- **Phase 0 — Foundation: done.**
  - Firebase Auth + Firestore + Functions + Crashlytics + Privacy Manifest подключены.
  - DI через [Features/App/Domain/ServiceContainer.swift](../Features/App/Domain/ServiceContainer.swift).
  - Дизайн-система: `AppColors`, `AppSpacing`, `AppShape`, `AppShadow`, `AppIcon`, `AppButton`, `AppCard`, `AppDivider`, `EmptyState`, `ListRow`, `InfoBanner`.
  - Модели: `Money` (Decimal + ISO-4217), `Location.Place` v2 (ISO countryCode), `Record` v2, `UserProfile`.
  - Каталоги: bundled JSON в [Features/Catalog/Resources/](../Features/Catalog/Resources/) (drink types/sizes, place types).
  - FX: [Features/FX/](../Features/FX/) + Cloud Function [functions/src/fx/refresh.ts](../functions/src/fx/refresh.ts) пишет `/fx/{date}`.
  - Records subcollection `/users/{uid}/records/{id}` + правила в [firestore.rules](../firestore.rules).
  - Локализация: String Catalog [Shared/Resources/Localizable.xcstrings](../Shared/Resources/Localizable.xcstrings).

- **Phase 1 — Onboarding & Auth: done.**
  - Email + password, Sign in with Google, Sign in with Apple — все реализованы в [Features/Auth/](../Features/Auth/).
  - `UserProfile` создаётся при регистрации.
  - Welcome screen + анонимный режим — отложены (см. "Открытые решения").

- **Phase 2 — Home: done по букве (кроме C29).**
  - Identity header (avatar/initials, имя, страна, "Member since {Month Year}", email), lifetime stats card, trends card (10-day cups + sparkline + %-change pill, rolling-365 spent), recent activity, sticky Add CTA — готовы.
  - `HomeStats.compute(now:calendar:)`: 10-day metric на calendar-day-семантике (today + 9 предыдущих дней), invariant `cupsLast10Days == series.reduce(0, +)`. `cupsLast10DaysChangePercent` сравнивает с предыдущим 10-дневным окном; nil, когда нет базы.
  - `HomeMemberSinceFormatter` — выделенный formatter поверх `Date.FormatStyle().year().month(.wide)` для тестируемого вывода в локалях.
  - `HomeViewModel` + полное unit-покрытие (boundary, calendar-spanning, FX-cases, sparkline-buckets, knee-cases для %-change, formatter-tests на en_US/ru_RU).
  - AddRecord v2 c full geo-flow (map preview + DetailMap + Search), валидации (`maxAllowedDate`, `amount > 0`).
  - Остаток (см. "Известные долги"): только C29 firestore rules tests — он Java-blocked.

- **Phase 3 — Add Record (custom drink/size/place + photo + rating + numpad): kickoff проведён, имплементация стартует.**
  - Базовый AddRecord уже сделан в рамках Phase 2. Решения по Phase 3 зафиксированы (см. ниже).
  - **Решения kickoff (2026-04-27):**
    - **D1. Хранение custom-сущностей** — `(b)` subcollections `/users/{uid}/drinkTypes/`, `/users/{uid}/drinkSizes/`, `/users/{uid}/placeTypes/`. System-каталог остаётся bundled JSON. Live-листенеры через `CatalogService`. Hybrid (remote system override) — отложен до Phase 9.
    - **D2. Free / Premium boundary** — `(B)` квоты во Free: до 3 custom drinks + 3 custom sizes + 3 custom places. Premium — unlimited. Photo: 1 Free / multi Premium. Rating + note — без ограничений во Free.
    - **D3. Custom numpad** — `(b)` bottom sheet по тапу на price field. Apple Wallet-style большие digits, currency selector сверху numpad'а с searchable list, decimal-separator из локали, лимит знаков после запятой по `Locale.currencyDigits`.
    - **D4. Photo schema** — единое поле `photoURLs: [String]` в `Record`, валидация лимита во ViewModel/EntitlementsService, Firebase Storage path `/users/{uid}/records/{recordId}/photo_{n}.jpg`, resize до 1080px long edge JPEG q=0.8.
    - **D5. Rating + note placement** — disclosure section "Optional details" внизу формы. 5 tappable ★ с reset-on-second-tap, multi-line `TextField` 3–6 строк с counter `n/1000`.
    - **D6. Порядок имплементации** — cheapest-first: **C30** rating+note → **C31** numpad+currency search → **C32** custom drink types → **C33** custom drink sizes → **C34** custom place types → **C35** Free/Premium gate (квоты + EntitlementsService stub) → **C36** photo (Storage + UI + миграция Record) → **C37** Cloud Function для cleanup'а Storage.

- **Phase 4 — Charts: не начат.**

- **Phase 5 — Calendar: не начат.**

- **Phase 6 — GeoMap: не начат.**

- **Phase 7 — Settings: отложено.**
  - В `coffee.md` только наброски. Перед стартом нужна отдельная сессия согласования спеки.

- **Phase 8 — Achievements: не начат.**

- **Phase 9 — Release Prep: не начат.**

- **Phase 10 — Monetization: не начат.**

## Известные долги

- **C29 — Firestore Security Rules integration tests.** Заблокирован: на машине нет Java JDK 11+, который требуется для Firestore Emulator (используется `@firebase/rules-unit-testing`). Связан с Phase 0. Разблокируется отдельно.
- **Phase 1 — анонимный режим и welcome-экраны.** Не сделаны. Решено отложить до полной готовности Home/AddRecord, но перед публичным релизом обязательны.

## Открытые решения

Эти вопросы нужно закрыть до старта соответствующих фаз.

- **Final Free / Premium split — общая стратегия по фазам** (Phase 0/10). Phase 3 свою часть зафиксировал (см. D2). Phase 4 (Charts: CSV vs PDF), Phase 7 (Settings), Phase 8 (Achievements) — ещё нет.
- **Target locales для i18n** (Phase 0/9). По умолчанию ориентир — 8 языков (en, ru, es, de, fr, it, pt-BR, ja), но финальный список не зафиксирован.
- **Settings full spec** (Phase 7). В `coffee.md` только наброски. Нужна отдельная сессия со списком разделов и фич.
- **Achievements: client-only vs Cloud Function** (Phase 8). Предварительно client-only через `AchievementEvaluator`, но окончательно не подтверждено.

## Next steps

Ближайшие 1–3 сессии:

1. **C33 — Custom drink sizes.** Аналогично C32 для размеров (volumeML + name), но с inline-редактированием в существующей строке picker'а.
2. **C34 — Custom place types.** Аналогично C32 для типов мест; emoji выбирается из `EmojiKeyboardView` или текстового поля.
3. **C35 — Free/Premium gate.** Квоты 3/3/3 на custom-сущности + `EntitlementsService` stub.

C29 (Firestore rules integration tests) разблокируется отдельно, как только установим Java JDK 11+. Эта задача может идти параллельно с Phase 3.

## История обновлений

- **2026-04-26** — документ создан. Зафиксирован статус после завершения C28 (Home v2 + period-aware stats).
- **2026-04-26** — Phase 2 polish, шаг 1: `spentThisYear` → `spentLast365Days` (rolling-365). Обновлены `HomeStats`, `HomeViewModel`, `HomeView`, локализация (`home.trends.last365Days` "Last 365 days" / "За год"), тесты (17 кейсов в `HomeStatsTests`, включая boundary, calendar-spanning, foreign-currency, future-records). Build + tests зелёные.
- **2026-04-26** — Phase 2 polish, шаг 2: %-change pill + sparkline для 10-day cups. `HomeStats` пополнен полями `cupsLast10DaysChangePercent: Double?` и `cupsLast10DaysSeries: [Int]` (10 buckets, oldest-first); 10-day окно переведено на calendar-day-семантику с инвариантом `cupsLast10Days == series.reduce(0, +)`. `HomeTrendsCard` рендерит sparkline через `Swift Charts` (line + area gradient, без осей) и delta-pill (зелёный success / красный error). Локализация: `home.trends.last10Days.changeUp/changeDown %lld` для VoiceOver. Тесты: 12 кейсов в `HomeStatsTests` (boundary `nineDaysAgo` / `tenDaysAgo` / `excludesAncientPrior`, sparkline buckets, positive/negative/zero/nil change), `HomeViewModelTests` без изменений (40 кейсов всего зелёные). Build + tests зелёные.
- **2026-04-26** — Phase 2 polish, шаг 3: "Member since {Month Year}" в identity header. Новый `HomeMemberSinceFormatter` (`Features/Home/Presentation/`) поверх `Date.FormatStyle().year().month(.wide)` с явным `Locale`-параметром для тестируемости. `HomeIdentityHeader` показывает строку между country и email. Локализация: `home.identity.memberSince %@` ("Member since %@" / "С нами с %@"). Тесты: 4 кейса в `HomeMemberSinceFormatterTests` (en_US exact match, ru_RU contains "апрель"+"2026", стабильность, отсутствие time/day-сепараторов). Build + tests зелёные. **Phase 2 готова по букве**, остался только C29 (Java-blocked).
- **2026-04-27** — Phase 3 kickoff. Зафиксированы 6 решений (D1–D6): subcollections для custom-сущностей, квоты 3/3/3 во Free, bottom-sheet numpad, единое `photoURLs: [String]` + Storage 1080px JPEG, disclosure "Optional details" для rating+note, cheapest-first порядок (C30 rating/note → C31 numpad → C32–C34 custom entities → C35 entitlements → C36 photo → C37 cleanup function). Plan не редактировался — решения относятся к открытым деталям внутри Phase 3 scope. Старт C30.
- **2026-04-27** — C30 закрыт. В `AddRecordView` добавлен раздел `DisclosureGroup("addRecord.section.optional")` (закрыт по умолчанию) с двумя контролами: 5-звёздочный `AddRecordRatingPicker` (reset-on-second-tap, accessibilityAdjustableAction для VoiceOver — без явного `.accessibilityAddTraits(.isAdjustable)`, потому что `AccessibilityTraits` его не экспортирует) и multi-line `TextField` для notes (3–6 строк, .sentences capitalisation, контр-индикатор `n/1000` с переходом на `Color.app.warning` при достижении лимита). Поля `rating: Int?` и `notes: String` уже были зарезервированы в `AddRecordDraft` (Phase 0), плюс `maxNotesLength = 1000`. `submit()` тримит notes и обнуляет blank, обрезает overlong по `prefix(maxNotesLength)`. Иконка: добавлен `case starOutline = "star"` в `AppIcon`. Локализация: 6 новых ключей (`addRecord.section.optional`, `addRecord.field.rating/notes`, `addRecord.placeholder.notes`, `addRecord.rating.unrated`, `addRecord.rating.value %lld`) en+ru. Тесты: новый `AddRecordRatingPickerTests` (10 кейсов: tap-to-set, tap-to-clear, increment/decrement clamping, decrement-from-1-clears) + 5 новых в `AddRecordViewModelTests` (rating persistence, notes trim/blank/truncation). Commit `9c08d87`.
- **2026-04-27** — Workflow tightening + catch-up. Создан [docs/legacy-reference.md](legacy-reference.md) — каталог удалённой MVVM-кодобазы с якорным коммитом `ce50ddc` и путями по фазам (Phase 3 polish, 4 Charts, 5 Calendar, 6 GeoMap, 7 Settings, 8 Achievements). В `.cursor/rules/phase-workflow.mdc` добавлены: (a) обязательный git-коммит после каждого закрытого C/полировочного шага (с условием green build + tests), (b) сверка со старой реализацией через `git show ce50ddc:<path>` перед стартом фазы. После этого — единый catch-up-коммит на всю Phase 0 (Clean Architecture rebuild) + Phase 2 (Home v2 + AddRecord v2 + polish 1-3) + docs + workflow rules, поскольку с C17 ничего не коммитилось и `Features/Home/` никогда не было в git, что не позволяет ретроактивно расщепить на чистые C-коммиты. Дальше — строго по C.
- **2026-04-27** — C32 polish: emoji quick-picks + preview в `AddCustomDrinkTypeSheet`. UX-баг: старый шит был `TextField`-ом, который открывал буквенную клавиатуру и пускал ASCII-буквы (например "M") — клиентский `isClientSideValid` не проверял `isEmojiPresentation`, поэтому юзер бил "Add" → доменная валидация отвергала → алерт. Переделано на 2-tap UX: круглый 96×96 preview сверху (default `☕`, swap live при выборе) + 2×5 grid кофе-themed quick-pick'ов (`☕🍵🧋🥤🥛🌱🍫🍨🍯` + "More" tile с `face.smiling`) + name-field с realtime `n/30` counter и inline-hint при превышении. "More" поднимает системный emoji-keyboard через новый `EmojiKeyboardField` ([Features/AddRecord/Presentation/EmojiKeyboardField.swift](../Features/AddRecord/Presentation/EmojiKeyboardField.swift)) — `UIViewRepresentable` поверх `UITextField` с override'нутыми `textInputContextIdentifier` и `textInputMode` для force-emoji-режима; coordinator принимает только графемы с `isEmojiPresentation`, остальное молча отклоняет. `isClientSideValid` теперь использует ту же `UserDrinkType.validate`, что и domain — кнопка "Add" не активируется для невалидного ввода. Локализация: добавлены `addRecord.customDrink.preview`, `addRecord.customDrink.moreEmoji`; удалены orphaned `addRecord.customDrink.emoji.label/.placeholder` и `addRecord.customDrink.name.label`. Build + 36 C32-тестов зелёные. Commit отдельный.
- **2026-04-27** — Workflow rule: добавлен раздел "Принципы качества и проактивности" в [.cursor/rules/phase-workflow.mdc](../.cursor/rules/phase-workflow.mdc). Зафиксированы UX-качества ("Apple-like / не перегружено / по-кофейному уютно", тактильность, инклюзивность) с эталоном `AddRecordPriceInputSheet`, и логические принципы (pure-core / thin-UI, domain-first, edge-cases на старте, fewer moving parts, инверсия зависимостей). Добавлено правило: при работе по плану параллельно анализировать и при необходимости предлагать более интересные варианты по логике/дизайну. Commit `fa3a1dd`.
- **2026-04-27** — C32 закрыт. Custom drink types: пользователь может добавлять свои напитки (name + emoji) в pickerе AddRecord. Domain — [Features/Catalog/Domain/UserDrinkType.swift](../Features/Catalog/Domain/UserDrinkType.swift) (UUID + name ≤30 / emoji-grapheme + createdAt; client-side `validate(name:emoji:)` через `isEmojiPresentation`) и [Features/Catalog/Domain/DrinkTypeChoice.swift](../Features/Catalog/Domain/DrinkTypeChoice.swift) (sum-тип `.system | .custom`, `stableID` для `Record.drinkTypeID`, статический resolver с fallback в `nil` для orphan-id). Data — [Features/Catalog/Domain/UserDrinkTypeRepository.swift](../Features/Catalog/Domain/UserDrinkTypeRepository.swift) (`observe`/`add`/`delete` на `userID`), `InMemoryUserDrinkTypeRepository` (NSLock-guarded storage, `AsyncStream` observers), `FirestoreUserDrinkTypeRepository` (snapshot listener, owner-check), `UserDrinkTypeFirestoreMapper`. DI — `userDrinkTypeRepository` подключён в `ServiceContainer.live()`/`.preview()`, в `HomeViewModel` (resolver для recent activity) и в `AddRecordViewModel` (live observe + `addCustomDrinkType` / `deleteCustomDrinkType` / `selectedDrinkTypeChoice`). UI — `AddRecordDrinkPicker` секционирован: "My drinks" (recency desc, swipe-to-delete) + "Standard" + toolbar `+` открывает `AddCustomDrinkTypeSheet` (medium detent, emoji-field с single-grapheme ограничением, name-field с counter + character-cap, alert на ошибки). `HomeRecordRow` рендерит emoji для `.custom` и SF Symbol/asset для `.system`, с fallback "Unknown drink" для orphan'ов. Firestore rules: `/users/{uid}/drinkTypes/{id}` owner-only + payload-валидация (`incomingDrinkTypeIsWellFormed()`: name string ≤30, emoji string ≤8 байт, createdAt timestamp). Локализация: 21 новый ключ (`addRecord.customDrink.*` для шита, `addRecord.drinkType.add/.section.my/.section.standard`, `home.recent.drink.unknown`) en+ru. Тесты — 36 новых кейсов: `UserDrinkTypeTests` (12: trim+limits на name, single-emoji-grapheme, ASCII/digit/whitespace rejection); `DrinkTypeChoiceTests` (9: resolve по system/custom UUID, nil для orphan, namespacing id/stableID, displayName); `InMemoryUserDrinkTypeRepositoryTests` (5: empty/seeded emit, add/delete emit, multi-user isolation); `AddRecordViewModelCustomDrinkTests` (10: drinkTypeChoices ordering, validation/permission/offline error mapping, auto-select после add, clear selection при delete orphaning). Полный suite зелёный. Commit отдельный.
- **2026-04-27** — C31 закрыт. Custom numpad bottom sheet (`AddRecordPriceInputSheet`) заменил inline `TextField` для цены: tappable price-row на форме открывает sheet с большим Apple Wallet-style amount display, currency-chip'ом (push в существующий `AddRecordCurrencyPicker` через внутренний `NavigationStack`), и 4×3 numpad'ом (digits 1–9 / `.` / 0 / ⌫). Введён pure-logic engine [Features/AddRecord/Presentation/AddRecordNumpadEngine.swift](../Features/AddRecord/Presentation/AddRecordNumpadEngine.swift): `appending(digit:to:currencyCode:)`, `appendingDecimalSeparator(to:currencyCode:)`, `backspaced(text:)`, `cleared()`, `displayString(text:locale:)`, `fractionDigits(forCurrencyCode:)`. Лимит fraction-digits — из `NumberFormatter` (USD=2, JPY=0, BHD=3); separator-key disabled для 0-fraction валют. Display сохраняет trailing zeroes ("1.20" не схлопывается в "1.2") и группирует integer часть по локали. Канонический формат — dot-separated; локаль-aware рендер только в display. Tests: новый `AddRecordNumpadEngineTests` (28 кейсов: digits, leading-zero replacement, fraction caps, BHD vs USD, separator на JPY, backspace, display для en_US/ru_RU, preservation trailing chars, integer-cap). Локализация: 3 новых ключа (`addRecord.field.amount`, `addRecord.priceInput.done`, `addRecord.numpad.backspace`) en+ru. Build + lint + 39+ AddRecord-тестов зелёные. Commit отдельный.
