# Phase Status — где мы сейчас

> Живой документ. Обновляется в конце каждой сессии. Стабильная карта фаз — в [phase-plan.md](phase-plan.md). Product spec — в [coffee.md](../coffee.md). Legacy MVVM-код по фазам — в [legacy-reference.md](legacy-reference.md).

**Дата последнего обновления:** 2026-04-27.

## Где мы сейчас

Phase 0 (Foundation) и Phase 1 (Onboarding & Auth) закрыты. Phase 2 (Home) закрыта по букве — все три polish-шага сделаны, остался только блокированный C29 (Firestore rules tests на Java). Phase 3+ ещё не начат.

**Идёт сейчас:** ничего. Phase 2 готова к фиксации; следующий ход — Phase 3 kickoff session.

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

- **Phase 3 — Add Record (custom drink/size/place + photo + rating + numpad): не начат.**
  - Базовый AddRecord уже сделан в рамках Phase 2 (нужен для записи в Firestore). Кастомные сущности, custom numpad, фото, рейтинг — ещё не сделаны.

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

- **Final Free / Premium split** (Phase 0/10). Сейчас есть предварительный из `phase-plan.md`, но не утверждён.
- **Target locales для i18n** (Phase 0/9). По умолчанию ориентир — 8 языков (en, ru, es, de, fr, it, pt-BR, ja), но финальный список не зафиксирован.
- **Settings full spec** (Phase 7). В `coffee.md` только наброски. Нужна отдельная сессия со списком разделов и фич.
- **Achievements: client-only vs Cloud Function** (Phase 8). Предварительно client-only через `AchievementEvaluator`, но окончательно не подтверждено.
- **Custom DrinkType/Size/PlaceType — формат хранения** (Phase 3). Предварительно: отдельные коллекции с `ownerId`. Нужно подтвердить и описать схему.
- **Custom numpad для цены** (Phase 3). Дизайн ещё не делали; нужен прототип перед имплементацией.

## Next steps

Ближайшие 1–3 сессии:

1. **Phase 3 kickoff session.** Только обсуждение, без кода. Цель — зафиксировать спеку custom-сущностей (drink type / size / place), дизайн ввода цены (numpad), формат фото/рейтинга/заметки. Согласовать порядок имплементации и Free/Premium-границу для custom-сущностей.
2. **Phase 3 implementation, итерация 1.** Custom drink types: схема хранения, CRUD-UI, миграция в `RecordRepository` / `CatalogService`.
3. **Phase 3 implementation, итерация 2.** Custom sizes + custom place types по той же модели.

C29 (Firestore rules integration tests) разблокируется отдельно, как только установим Java JDK 11+. Эта задача может идти параллельно с Phase 3.

## История обновлений

- **2026-04-26** — документ создан. Зафиксирован статус после завершения C28 (Home v2 + period-aware stats).
- **2026-04-26** — Phase 2 polish, шаг 1: `spentThisYear` → `spentLast365Days` (rolling-365). Обновлены `HomeStats`, `HomeViewModel`, `HomeView`, локализация (`home.trends.last365Days` "Last 365 days" / "За год"), тесты (17 кейсов в `HomeStatsTests`, включая boundary, calendar-spanning, foreign-currency, future-records). Build + tests зелёные.
- **2026-04-26** — Phase 2 polish, шаг 2: %-change pill + sparkline для 10-day cups. `HomeStats` пополнен полями `cupsLast10DaysChangePercent: Double?` и `cupsLast10DaysSeries: [Int]` (10 buckets, oldest-first); 10-day окно переведено на calendar-day-семантику с инвариантом `cupsLast10Days == series.reduce(0, +)`. `HomeTrendsCard` рендерит sparkline через `Swift Charts` (line + area gradient, без осей) и delta-pill (зелёный success / красный error). Локализация: `home.trends.last10Days.changeUp/changeDown %lld` для VoiceOver. Тесты: 12 кейсов в `HomeStatsTests` (boundary `nineDaysAgo` / `tenDaysAgo` / `excludesAncientPrior`, sparkline buckets, positive/negative/zero/nil change), `HomeViewModelTests` без изменений (40 кейсов всего зелёные). Build + tests зелёные.
- **2026-04-26** — Phase 2 polish, шаг 3: "Member since {Month Year}" в identity header. Новый `HomeMemberSinceFormatter` (`Features/Home/Presentation/`) поверх `Date.FormatStyle().year().month(.wide)` с явным `Locale`-параметром для тестируемости. `HomeIdentityHeader` показывает строку между country и email. Локализация: `home.identity.memberSince %@` ("Member since %@" / "С нами с %@"). Тесты: 4 кейса в `HomeMemberSinceFormatterTests` (en_US exact match, ru_RU contains "апрель"+"2026", стабильность, отсутствие time/day-сепараторов). Build + tests зелёные. **Phase 2 готова по букве**, остался только C29 (Java-blocked).
- **2026-04-27** — Workflow tightening + catch-up. Создан [docs/legacy-reference.md](legacy-reference.md) — каталог удалённой MVVM-кодобазы с якорным коммитом `ce50ddc` и путями по фазам (Phase 3 polish, 4 Charts, 5 Calendar, 6 GeoMap, 7 Settings, 8 Achievements). В `.cursor/rules/phase-workflow.mdc` добавлены: (a) обязательный git-коммит после каждого закрытого C/полировочного шага (с условием green build + tests), (b) сверка со старой реализацией через `git show ce50ddc:<path>` перед стартом фазы. После этого — единый catch-up-коммит на всю Phase 0 (Clean Architecture rebuild) + Phase 2 (Home v2 + AddRecord v2 + polish 1-3) + docs + workflow rules, поскольку с C17 ничего не коммитилось и `Features/Home/` никогда не было в git, что не позволяет ретроактивно расщепить на чистые C-коммиты. Дальше — строго по C.
