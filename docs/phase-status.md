# Phase Status

> Живой документ. Обновляется в конце каждой сессии — только то, что **изменилось**.
> Стабильная карта фаз — в [phase-plan.md](phase-plan.md). Product spec — в [coffee.md](../coffee.md). Legacy MVVM-код по фазам — в [legacy-reference.md](legacy-reference.md).
>
> **Audit trail** (что когда сделано) — `git log` + commit messages + agent transcripts. Отдельная "История обновлений" больше не ведётся: за два года она разрослась до ~900 KB и перестала читаться инструментами.

**Last update:** 2026-05-24 — closed C79 (About section + Export records as CSV + Phase 7 v1 done). Privacy / Terms / Contact / Share / Rate / Version → "What's New" drill-down + Export-all CSV row, all wired. Settings → Data section dropped (placeholder rows removed). 11 new tests (5 SettingsCSVExport + 5 WhatsNewCatalog + 6 AppLinks); full suite 1222 passed.
**Active phase:** Phase 7 — Settings v1 ✅ done. Phase 8 (Achievements full UI) is the next big surface.
**Next checkpoint:** No mandatory C in Phase 7 left. Open polish/debt items: `reactive-base-currency-partial-fix-c68polishv1` (user-bug, recommended to close before Phase 8), `phase10-legal-content-and-hosting` (write privacy/terms text + host + register support email — required before App Store submission).

## Snapshot

- **Phase 0 — Foundation** ✅ — Firebase Auth/Firestore/Functions/Crashlytics/Privacy Manifest, ServiceContainer DI, design system, models (Money/Place/Record/UserProfile), bundled catalogs, FX, Firestore rules, String Catalog.
- **Phase 1 — Onboarding & Auth** ✅ — Email+password, Google, Apple. Welcome screen + анонимный режим — отложены (см. debts).
- **Phase 2 — Home v1** ✅ (по литере). C29 (Firestore-rules integration tests) blocked Java JDK.
- **Phase 3 — AddRecord (custom drink/size/place + photo + rating + numpad)** ✅ — C30–C37 closed. Photo upload работает архитектурно, но Storage не provisioned в проде (см. `firebase-storage-blaze-blocked`).
- **Phase 4 — Charts** ✅ — C39–C51 closed, CSV/PDF export с Premium-gating через `EntitlementsService.canExportPDF()`.
- **Phase 5 — Calendar** ✅ — C52–C56 closed (month grid + day-detail + agenda).
- **Phase 6 — GeoMap** ✅ — C57–C65 closed (Pins + Countries modes, ISO overrides, country prefill в AddRecord).
- **Phase 7 — Settings** ✅ v1 done — C73–C77 + C77 polish v1/v2 + C79 closed; C78 dropped (см. `c78-data-section-dropped`). Settings tab live: Account + Appearance + Preferences (Base currency, My Catalogs CRUD) + About (Privacy / Terms / Contact / Share / Rate / Export records / Version → What's New). Notifications (Phase 7.5), Shortcuts/Siri, App icon picker, Subscription — отложены в Phase 9/10.
- **Phase 8 — Achievements** — pure-core готов в Phase 2 рамках (`AchievementEvaluator`, 8 achievements + tests + AchievementStripView). UI surface (full screen / passport feature) — не начат.
- **Phase 9 — Notifications / Shortcuts / Siri** — не начат.
- **Phase 10 — Subscription / App icons / Release prep** — не начат.

## Known debts

Короткие записи с `id` для ссылок из коммитов / decisions. Резолв = удалить bullet (история — в git log).

- **`firebase-storage-blaze-blocked`** — проект на Spark plan, Storage в `europe-west1` требует Blaze. Карта пользователя не принимается в Google Pay/billing. Workflow: спрашивать про unblock в начале каждой сессии и при закрытии каждой фазы (особенно Phase 7 если потребуется аватар-upload, иначе Phase 9 release prep). Hard deadline — Phase 9.
- **`account-delete-firestore-cleanup`** — `Auth.deleteUser()` уничтожает auth account, но Firestore subcollections (`records`, `customDrinks`, `customSizes`, `customPlaces`, `users/{uid}`) остаются orphan. Apple-compliance НЕ нарушает, GDPR — нарушает. Fix через Cloud Function `auth.user().onDelete(...)` server-side batch-delete (~80–150 LoC). Phase 9 / 10.
- **`account-delete-silent-reauth`** — на `AuthError.requiresRecentLogin` сейчас alert "Sign out + sign back in + retry". Идеальный UX — silent re-auth через сохранённый refresh token / Apple credential / Google ID token. ~150–200 LoC + provider detection. Phase 9 если smoke реальных юзеров покажет friction.
- **`c29-firestore-rules-tests`** — `@firebase/rules-unit-testing` требует Java JDK 11+, на машине нет. Phase 0 leftover. Решается отдельной установкой.
- **`welcome-anonymous-mode`** — Phase 1 leftover. Не блокирует, но обязательно до публичного релиза.
- **`geomap-countries-metal-leak`** — watch на 177 NE 110m polygons через iOS 17 SwiftUI Map. Если smoke покажет hitching — fallback план: переписать `CountriesMapView` через `UIViewRepresentable<MKMapView>` + `MKPolygon` (~150 LoC representable + ~80 LoC миграции).
- **`geomap-search-deferred`** — поиск по своим записям (drink / city / place name → tap → zoom + select pin). Отдельный C-чекпоинт после Phase 6, scope не зафиксирован.
- **`charts-many-items-scaling`** — Top-N + synthetic "Other" bucket для `groupBy = .country` у traveller-юзера (>15 items в donut/bar становится нечитаемо). Делать только если smoke реальных юзеров покажет необходимость.
- **`charts-drink-icon-confusion`** — `cup.and.saucer.fill` сейчас в трёх местах (measure cups + groupBy drinkType selector + donut center decoration). Кандидаты: `mug.fill` / `leaf.fill`. Polish-чекпоинт после стабилизации Phase 4.
- **`donut-carousel-peek-at-rest`** — peek соседних слайдов виден во время drag, исчезает at rest. 3 попытки полировки не сошлись. Visual, не functional. Deferred.
- **`home-insights-i3-i5-i6-roadmap`** — план Home v2 (`~/.cursor/plans/home_v2_redesign_a84330ea.plan.md`) описывал I3 Travel coffee / I5 Discovery / I6 Spend rhythm. В реализации (C67) их заменили на favouriteCity / bestRatedDrink / favouritePlaceType. Roadmap для будущих C: настоящий travel-distance insight (требует profile.homeCity или geohash), spend-rhythm chart, discovery counter ("tried N of M bundled drink types").
- **`reactive-base-currency-partial-fix-c68polishv1`** — **не закрытый user bug**. Edit Profile → меняешь baseCurrencyCode → Save → на Home `lifetime.totalSpent` НЕ пересчитывается reactively. Tab-switch даёт частичное обновление (только same-currency records). C68 polish v1 (коммит `6cbc742`) сделал инфраструктуру (`updateBaseCurrency` методы + `.onChange` + 7 тестов passing), **симптом остался**. Гипотеза: `RootView.mainTab(...)` пересоздаёт `HomeViewModel` на profile change → fresh VM с `fxSnapshot = nil` → recompute в degraded mode → `.task` SwiftUI не re-fires для нового VM из-за structural identity. Fix-направления (от дешёвого к дорогому): (A) кэшировать VMs по `user.uid` в RootView, (B) force FX reload в `updateBaseCurrency` async, (C) глобальный FX cache на ServiceContainer level. Workaround сейчас — force-quit + cold launch. Должен затронуть Calendar и GeoMap VMs тоже — нужен аудит.
- **`dev-account-orphan-records`** — у dev-аккаунта `kolpGhkjsZhpoX5FOxRPfbhYsoM2` есть записи с `record.date < profile.createdAt` (4 из 6). Старые testdata, сделанные до того, как закрепили инвариант "никаких записей до регистрации". Чистка вручную в Firestore консоли когда удобно.
- **`edit-record-cross-tab`** — отдельный C-чекпоинт. В Charts/Calendar/GeoMap swipe-row сейчас только Delete. Edit заслуживает unified flow (наиболее естественно — переиспользовать `AddRecordView` с `editingRecord: Record?`, как в legacy `ce50ddc:CalendarTabView`). Phase 7 Settings → Data естественный момент.
- **`calendar-charts-swipe-corner-radius-quirk`** — `List(.insetGrouped) + .swipeActions` рендерит прямоугольный край Delete-кнопки на ~1 секунду до того, как round mask догоняет. Visual, не functional. Корень — UICollectionView clipping. В C77 polish v1 уже написан кастомный `SwipeableRow` (`Features/Settings/Presentation/MyCatalogs/SwipeableRow.swift`, `DragGesture` + clip-by-card) — можно промоутить в design-system и подменить им `swipeActions` в Charts/Calendar/GeoMap при `edit-record-cross-tab`.
- **`c68-polish-v1-infrastructure-only`** — связан с `reactive-base-currency-partial-fix-c68polishv1`. Инфраструктура (mutable `baseCurrencyCode` + `updateBaseCurrency` API + tests) сохранена в codebase под будущий настоящий fix. Само по себе не баг.
- **`phase10-legal-content-and-hosting`** — все ссылки в Settings → About сейчас плейсхолдеры (`AppLinks.swift` → `https://example.com/coffee/privacy`, `https://example.com/coffee/terms`, `support@example.com`, App Store ID `0000000000`). Перед App Store submission (Phase 10 release prep) надо: (1) написать Privacy Policy текст (можно через [termly.io](https://termly.io) / [iubenda.com](https://iubenda.com) / [app-privacy-policy-generator.firebaseapp.com](https://app-privacy-policy-generator.firebaseapp.com) — заполнить форму, выгрузить HTML), (2) написать Terms of Service (опционально для бесплатной v1, обязательно к Phase 10 Subscription), (3) хостить оба HTML на GitHub Pages в репо типа `coffee-legal` (бесплатно), (4) зарегистрировать support-email (Cloudflare Email Routing → forward на личный Gmail — бесплатно, выглядит профессионально), (5) после первого Apple-build получить Apple ID — заменить `0000000000` в `appStoreProductURL`. После всех 5 шагов — один-edit-one-file правка в `Features/Settings/Domain/AppLinks.swift`. Apple App Store **обязательно требует** работающий Privacy URL на submission для приложения с Auth + аналитикой (у нас Firebase Auth + Firestore + Crashlytics). Hard deadline — Phase 10.

## Open decisions

- **`final-free-premium-split-phase8-10`** — Phase 7 закрыта (см. `phase-plan.md` § Phase 7). Phase 3 и Phase 4 закрыты (D2 + D11). Phase 8 (Achievements) и Phase 10 (Subscription) — не зафиксированы.
- **`i18n-target-locales`** — ориентир 8 языков (en, ru, es, de, fr, it, pt-BR, ja), но финальный список не подтверждён. Phase 0/9.
- **`achievements-client-vs-cloud-function`** — предварительно client-only через `AchievementEvaluator` (уже работает), но окончательно не подтверждено. Phase 8.
- **`coffee-passport-feature`** — лента visited countries в виде штампов с датой first visit + cups counter. Эмоциональный hook + social-share material. Принадлежит Phase 8 / GeoMap cross-link. Scope не зафиксирован.
- **`units-toggle-deferred-indefinitely`** — Phase 7 / C76 закрыли БЕЗ Units toggle. Honest YAGNI: реальная польза только для US (~10% audience), `MeasurementFormatter(usage: .asProvided)` уже locale-локализует символ. **Триггер реинтродукции** — реальный пользовательский запрос от US-audience (TestFlight feedback / App Store review).
- **`i9-passport-tile-placeholder`** — план Home v2 указывал "I9 Passport — заглушка `Coming with Phase 8`" 9-я плитка в grid'е. Отложено. Альтернатива — surface через GeoMap tab tile + deeplink из Home. Закрываем при Phase 8 / Coffee Passport решении.
- **`c78-data-section-dropped`** — закрыто 2026-05-24. Phase 7 / Settings → Data секция целиком удалена из roadmap. Логика: (1) **Clear cache** не имеет user-facing значения сегодня (Firestore сам LRU-управляет своим offline-кэшем 100 MB cap, image previews — Phase 9 long-pole), кнопка путала бы юзера ("я что-то ломаю?"). (2) **Export CSV** уже работает в Charts → RecordsSheet (per-slice, C50). Дублировать отдельной секцией ради одной строки — UI-overhead. Решение: одна строка **"Export records as CSV"** в About (C79), запускает `ChartsCSVExporter.format(allRecords)` → `UIActivityViewController` без drill-down. Покрывает GDPR/data-portability trust signal без отдельного раздела. PDF / JSON export — Premium, отложены до Phase 10.

## Next steps

1. **`reactive-base-currency-partial-fix-c68polishv1`** — закрыть user-bug перед Phase 8. Рекомендую (A) кэшировать VMs по `user.uid` в `RootView` — ~30–50 LoC, минимально инвазивно. Аудит: затронуты ли HomeViewModel + ChartsViewModel + CalendarViewModel + GeoMapViewModel (все читают `profile.baseCurrencyCode`).

2. **Phase 8 — Achievements full UI surface.** Pure-core готов с Phase 2 (`AchievementEvaluator` + 8 achievements + tests + `AchievementStripView` на Home). Не сделан: full screen в отдельном табе или drill-down из Home, "Coffee passport" feature (см. `coffee-passport-feature` в Open decisions), achievement detail sheet с narrative.

**Storage unblock check** (workflow rule): спрашивать пользователя в начале каждой сессии и при закрытии каждой фазы — решился ли вопрос с картой / Blaze. Если да → Storage Get started в `europe-west1` + `firebase deploy --only storage` + `firebase deploy --only functions` (C37 reaper) + manual smoke photo flow.
