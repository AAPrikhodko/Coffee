# Legacy Reference — карта старой кодобазы

> Каталог удалённой MVVM-кодобазы для будущих сессий. Файлы сохранены в git и доступны через `git show <commit>:<path>`. Не для копирования один-в-один — для понимания логики, UX-решений и алгоритмов перед переписыванием на Clean Architecture.

## Якорный коммит

Все legacy-файлы лежат в коммите **`ce50ddc`** (`Misc: legacy tweaks + product spec doc`) и в более ранних. Коммит, который их удаляет, — catch-up Phase 0 + Phase 2 (см. `git log`).

Когда понадобится посмотреть, как что-то было сделано в старой версии:

```bash
git show ce50ddc:View/Tabs/Charts/ChartsTabView2.swift
git show ce50ddc:"View/Tabs/GeoMap/CountriesMap/CountriesMapView.swift"
git log --all --oneline -- "View/Tabs/Charts/"
git log --all -p -- "View Model/Record/NewRecordViewModel.swift"
```

При необходимости файл можно временно вернуть в working tree:

```bash
git checkout ce50ddc -- "View/Tabs/Charts/ChartsTabView2.swift"
git restore "View/Tabs/Charts/ChartsTabView2.swift"  # откатить обратно
```

## Зачем это нужно

В старой кодобазе много **зрелого UX и алгоритмов**, которые мы переписываем на Clean Architecture, но логику стоит унаследовать:

- готовые формулы агрегатов (по типу напитка, стране, городу),
- проверенные паттерны взаимодействия (карусели типов кофе, segmented-сайзы, ввод цены),
- кластеризация пинов на карте, оверлей границ стран,
- работа с `DateInterval` для фильтров.

Цель — **не повторить ошибок** прошлой архитектуры (тесная связь с `@Environment` ViewModels, отсутствие тестов, mixed concerns в View), но **сохранить продуктовые решения**.

## Каталог по фазам

### Phase 3 — Add Record (полировка: numpad, photo, custom-сущности)

Старый AddRecord уже дальше нашего по UX (custom numpad, photo-picker, карусель типов). Брать как UX-спеку.

- `View/Shared/AddRecordView/AddRecordView.swift` — общая структура экрана.
- `View/Shared/AddRecordView/CofeePriceInput/CoffeePriceInput.swift` — кастомный ввод цены (numpad).
- `View/Shared/AddRecordView/CofeeTypeCarousel/CoffeeTypeCarousel.swift` — карусель типов кофе.
- `View/Shared/AddRecordView/CoffeeSizeSegment/CoffeeSizeSegment.swift` — segmented-выбор размера.
- `View/Shared/AddRecordView/AddRecordDetailsList/AddRecordDetailsListView.swift` — список деталей записи.
- `View/Shared/AddRecordView/AddRecordTitle/AddRecordTitleView.swift` — заголовок формы.
- `View/Shared/AddRecordView/FullMapView/` — старый map-picker (заменён на новый `Features/AddRecord/Presentation/LocationDetailMap*`, но логика поиска и select может пригодиться).
- `View/Shared/AddRecordView/LocationPickerView/{FullMapView2,PreviewMapView,SearchLocationsView}.swift` — старый picker с превью карты.
- `View Model/Record/NewRecordViewModel.swift` — стейт-машина формы (валидации, draft).
- `View/Shared/Buttons/AddDrinkButton.swift` — sticky CTA.

### Phase 4 — Charts

Самый важный legacy-блок. В новом проекте Charts ещё не начат, старая версия — ориентир по фичам и UX.

- `View/Tabs/Charts/ChartsTabView2.swift` (875 строк) — главный экран статистики, период-стейт-машина (`Week/Month/Year`), `GroupBy` (тип/страна/город), переключатель Spent/Cups/Liters.
- `View/Tabs/Charts/ChartsTabView.swift` — предыдущая версия (можно игнорировать, но в истории).
- `View/Tabs/Charts/DonutChartView.swift` — кастомный donut с анимацией.
- `View/Tabs/Charts/Stats/ByDrinkType/{StatByDrinkTypeView,StatByDrinkTypeBarChartView,StatByDrinkTypePieChartView,PreviewStatByDrinkTypeView}.swift` — разрез по типу напитка.
- `View/Tabs/Charts/Stats/ByExpenses/{StatByExpensesView,PreviewStatByExpensesView}.swift` — разрез по тратам.
- `View/Tabs/Charts/Stats/ByQuantity/{StatByQuantityView,DailyRecordsChartView,WeeklyRecordsChartView,MounthlyRecordsChartView,PreviewStatByQuantityView}.swift` — разрез по количеству чашек.
- `View/Tabs/Charts/ProfilePreview/{ProfilePreviewView,Profile/ProfileView}.swift` — preview-блок профиля внутри Charts.
- `View/Shared/StatTag/StatTag.swift` — atomic-плашка с метрикой.
- `Model/Stat.swift` — агрегаты: `byDrinkType`, `byCountry`, `byCity`. **Алгоритм** в `Stat.compute(...)` — основа для нового `ChartsStats` в Domain-слое.
- `Model/Filter.swift` — модель фильтра (period, group-by).

### Phase 5 — Calendar

- `View/Tabs/Calendar/CalendarTabView.swift` — главный экран календаря.
- `View/Tabs/Calendar/CalendarMonthGrid/CalendarMonthGridView.swift` — grid-вёрстка месяца.
- `View/Tabs/Calendar/CalendarDay/CalendarDayView.swift` — day-cell с записями.
- `View/Tabs/Calendar/RecordRow/RecordRowView.swift` — строка записи в day-detail.
- `View/Shared/DateIntervalPicker/DateIntervalPickerView.swift` — picker диапазона дат.
- `View/Shared/DateIntervalPicker/Month/MonthView.swift` — month-cell в picker'е.

### Phase 6 — GeoMap

Тоже большой legacy-блок. Кластеризация и country-overlay сделаны "по-боевому".

- `View/Tabs/GeoMap/GeoMapTabView.swift` — главный экран карты, переключатель режимов (`locations` / `countries`).
- `View/Tabs/GeoMap/LocationsMapView/LocationsMapView.swift` — карта с пинами + кластеризация + редактирование записи в pin-sheet.
- `View/Tabs/GeoMap/CountriesMap/CountriesMapView.swift` — overlay границ стран по `countries.json`, цвета "посещено / не посещено".
- `View/Tabs/GeoMap/Stats/GeoStatsView.swift` — детальная geo-статистика.
- `View/Tabs/GeoMap/StatsOverlay/StatsOverlayView.swift` — preview-оверлей со счётчиками стран/городов поверх карты.
- `Model/GeoMap.swift` — модель режимов карты.
- `countries.json` — данные границ стран (этот файл **сохранён**, не удалён, нужен для Phase 6).

### Phase 7 — Settings

Старого мало, но есть скелет.

- `View/Tabs/Settings/SettingsTabView.swift` — общий каркас экрана настроек.

### Phase 8 — Achievements

- `Model/AchievementType.swift` — список типов ачивок и условия. Перед Phase 8 свериться с актуальным списком в `coffee.md`.

### Старые модели (для справки, не к копированию)

Эти модели **уже переписаны** в `Features/*/Domain/` под Clean Architecture (`Money` вместо `Decimal+Currency`, `Location.Place v2` вместо старого `Place`, `Record v2`, `UserProfile`). Старые версии можно посмотреть для сравнения:

- `Model/Currency.swift` → теперь в `Features/Money/Domain/CurrencyCode.swift` + `CurrencyCatalog`.
- `Model/Place.swift`, `Model/PlaceType.swift` → теперь в `Features/Location/Domain/Place.swift` (с `coordinates`, `address`, `countryCode`, `placeTypeID`).
- `Model/Record.swift` → теперь в `Features/Records/Domain/Record.swift`.
- `Model/DrinkType.swift`, `Model/DrinkSize.swift` → теперь в `Features/Catalog/Domain/CatalogDrinkType.swift` + `CatalogDrinkSize.swift`.
- `Model/Shared/Coordinates.swift` → теперь в `Features/Location/Domain/Coordinates.swift` (`Location.Coordinates`).
- `Model/User.swift` → теперь `AuthUser` (`Features/Auth/Domain/AuthUser.swift`) + `UserProfile` (`Features/Profile/Domain/UserProfile.swift`).
- `Model/Filter.swift`, `Model/HomeTab.swift`, `Model/EquatableCoordinateRegion.swift` — UI-вспомогательные, переписать в новой архитектуре по месту.

### Устаревшее (не возвращаться)

Эти куски заменены полностью, новая версия лучше — смотреть только из любопытства.

- `View Model/Auth/AuthViewModel.swift`, `View/Shared/Auth/AuthView.swift` → заменены `Features/Auth/`.
- `View Model/Record/RecordsViewModel.swift` → заменён `Features/Records/Domain/RecordRepository.swift` + per-feature ViewModels.
- `View Model/Location/{LocationPickerViewModel,LocationSearchViewModel,LocationViewModel}.swift` → заменены `Features/Location/` + `Features/AddRecord/Presentation/Location*ViewModel`.
- `Data/Firebase/Firebase{Record,User}Repository.swift`, `Data/Protocols/{Record,User}Repository.swift` → заменены `Features/Records/Data/RecordFirestoreRepository.swift` + `Features/Profile/Data/FirestoreUserProfileService.swift`.
- `Managers/AuthManager.swift`, `Managers/LocationManager.swift` → заменены сервисами в `ServiceContainer` + `Features/Location/Data/`.
- `Features/Profile/Data/UserDefaultsUserProfileService.swift` (и его тесты) → заменён `FirestoreUserProfileService`.
- `Extentions/Extentions.swift` — мелкие хелперы, при необходимости перенести точечно в design-system.
- `View/Shared/Content/ContentView.swift` — старый root, заменён `RootView` + `AppRouter`.

## Как использовать каталог

Перед стартом фазы, у которой есть legacy-референс:

1. Открыть нужный раздел в этом файле.
2. По каждому пункту прочитать через `git show ce50ddc:<path>` — понять, **как было устроено поведение**.
3. **Не копировать код**. Извлечь: что считалось, какие edge-cases ловились, какие UX-решения работали.
4. Спроектировать новую реализацию на Clean Architecture (Domain → Data → Presentation), с тестами.
5. Если что-то в старой версии было **специально** не так и мы знаем, почему — записать в `phase-status.md` в "Открытые решения" / "Известные долги", чтобы не повторить.
