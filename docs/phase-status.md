# Phase Status

> Живой документ. Обновляется в конце каждой сессии — только то, что **изменилось**.
> Стабильная карта фаз — в [phase-plan.md](phase-plan.md). Product spec — в [coffee.md](../coffee.md). Legacy MVVM-код по фазам — в [legacy-reference.md](legacy-reference.md).
>
> **Audit trail** (что когда сделано) — `git log` + commit messages + agent transcripts. Отдельная "История обновлений" больше не ведётся: за два года она разрослась до ~900 KB и перестала читаться инструментами.

**Last update:** 2026-05-24 — closed C77 (My Catalogs CRUD).
**Active phase:** Phase 7 — Settings.
**Next checkpoint:** C77 polish v1 (visual consistency + Add CTA + warmer copy + 2-action swipe — после фидбека пользователя по C77 smoke).

## Snapshot

- **Phase 0 — Foundation** ✅ — Firebase Auth/Firestore/Functions/Crashlytics/Privacy Manifest, ServiceContainer DI, design system, models (Money/Place/Record/UserProfile), bundled catalogs, FX, Firestore rules, String Catalog.
- **Phase 1 — Onboarding & Auth** ✅ — Email+password, Google, Apple. Welcome screen + анонимный режим — отложены (см. debts).
- **Phase 2 — Home v1** ✅ (по литере). C29 (Firestore-rules integration tests) blocked Java JDK.
- **Phase 3 — AddRecord (custom drink/size/place + photo + rating + numpad)** ✅ — C30–C37 closed. Photo upload работает архитектурно, но Storage не provisioned в проде (см. `firebase-storage-blaze-blocked`).
- **Phase 4 — Charts** ✅ — C39–C51 closed, CSV/PDF export с Premium-gating через `EntitlementsService.canExportPDF()`.
- **Phase 5 — Calendar** ✅ — C52–C56 closed (month grid + day-detail + agenda).
- **Phase 6 — GeoMap** ✅ — C57–C65 closed (Pins + Countries modes, ISO overrides, country prefill в AddRecord).
- **Phase 7 — Settings** 🟡 in progress — C73–C77 closed, C77 polish v1 + C78 + C79 ahead.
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
- **`calendar-charts-swipe-corner-radius-quirk`** — `List(.insetGrouped) + .swipeActions` рендерит прямоугольный край Delete-кнопки на ~1 секунду до того, как round mask догоняет. Visual, не functional. Корень — UICollectionView clipping. Fix — кастомный `SwipeableListRow` через `ScrollView { LazyVStack }` + `DragGesture` + `UnevenRoundedRectangle(cornerRadii:)` (~80–120 LoC reusable component). Возврат — design-system C-чекпоинт между Phase 5 и Phase 6 (или в C77 polish v1, если идём через custom swipe для visual consistency).
- **`c68-polish-v1-infrastructure-only`** — связан с `reactive-base-currency-partial-fix-c68polishv1`. Инфраструктура (mutable `baseCurrencyCode` + `updateBaseCurrency` API + tests) сохранена в codebase под будущий настоящий fix. Само по себе не баг.

## Open decisions

- **`final-free-premium-split-phase8-10`** — Phase 7 закрыта (см. `phase-plan.md` § Phase 7). Phase 3 и Phase 4 закрыты (D2 + D11). Phase 8 (Achievements) и Phase 10 (Subscription) — не зафиксированы.
- **`i18n-target-locales`** — ориентир 8 языков (en, ru, es, de, fr, it, pt-BR, ja), но финальный список не подтверждён. Phase 0/9.
- **`achievements-client-vs-cloud-function`** — предварительно client-only через `AchievementEvaluator` (уже работает), но окончательно не подтверждено. Phase 8.
- **`coffee-passport-feature`** — лента visited countries в виде штампов с датой first visit + cups counter. Эмоциональный hook + social-share material. Принадлежит Phase 8 / GeoMap cross-link. Scope не зафиксирован.
- **`units-toggle-deferred-indefinitely`** — Phase 7 / C76 закрыли БЕЗ Units toggle. Honest YAGNI: реальная польза только для US (~10% audience), `MeasurementFormatter(usage: .asProvided)` уже locale-локализует символ. **Триггер реинтродукции** — реальный пользовательский запрос от US-audience (TestFlight feedback / App Store review).
- **`i9-passport-tile-placeholder`** — план Home v2 указывал "I9 Passport — заглушка `Coming with Phase 8`" 9-я плитка в grid'е. Отложено. Альтернатива — surface через GeoMap tab tile + deeplink из Home. Закрываем при Phase 8 / Coffee Passport решении.

## Next steps

1. **C77 polish v1** (рекомендован после смока C77 — пользователь подсветил 4 пункта):
   - (a) **Visual consistency** hub ↔ lists — переписать 3 list view'а с `List(.insetGrouped)` на coffee-pill `ScrollView { VStack(spacing: 0) { ForEach { row + rowDivider } } }` (как Settings root). Либо custom `SwipeableListRow` через `DragGesture` (~80–120 LoC, заодно закрывает `calendar-charts-swipe-corner-radius-quirk`), либо компромисс — оставить `List` с подкраской (теряем shadow + 16pt corners).
   - (b) **`+` toolbar в каждом list view** + counter "N/3" в section header (Free) — зеркало `AddRecordPickers` (`ToolbarItem(.topBarTrailing) { Button { Image("plus") } }` + `requestPresentAddCustomSheet` gate + `PaywallSheet` через `paywallSheetBinding`). Расширить `MyCatalogsViewModel` методами `requestPresentAddCustomSheet` + `paywallBlock` (~50–80 LoC, зеркало `AddRecordViewModel`). Расширить `EditCatalogItemSheet.Kind` с `.newDrinkType / .newPlaceType / .newDrinkSize` cases (или отдельный sheet для размеров — там numpad).
   - (c) **Empty state copy + footer rewrite** — убрать "Add new from + button on AddRecord" (anti-paragraph "уйди отсюда"), переписать в кофейном тоне ("Make it yours / your dalgona, your grandma's mocha…"). Premium hint строкой ниже когда Free и квота 0/3.
   - (d) **Swipe Edit + Delete pair** — расширение паттерна (текущий проект имеет swipe Delete-only во всех 4 records-list surfaces). Catalog item — namable atom, edit-on-swipe для него естественнее. Делать только в drinks/places (sizes остаются delete-only).
   - Размер: средний (~400–500 LoC + ~10–12 новых l10n keys).

2. **C78** — Data section: Export CSV (re-use `ChartsCSVExporter` через share sheet) + Clear cache (Firestore + image cache reset с confirmation). Мелкий-средний.

3. **C79** — About section: Privacy policy + Terms + Contact us + Share app + Rate on App Store + Version → "What's New" drill-down. Мелкий, в основном copy/links + готовые WhatsNew-entries.

**Storage unblock check** (workflow rule): спрашивать пользователя в начале каждой сессии и при закрытии каждой фазы — решился ли вопрос с картой / Blaze. Если да → Storage Get started в `europe-west1` + `firebase deploy --only storage` + `firebase deploy --only functions` (C37 reaper) + manual smoke photo flow.
