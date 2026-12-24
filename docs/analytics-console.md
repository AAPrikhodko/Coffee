# Аналитика: настройка консоли (C103c)

Код отправляет события сам (см. `Features/Analytics/Domain/AnalyticsEvent.swift`). Всё ниже делается руками в веб-консолях, один раз. Порядок важен только в одном месте: **кастомные измерения (шаг 2) не применяются задним числом** — заведи их до выпуска, иначе первые дни параметры событий в отчётах будут пустыми.

## Что отправляет приложение

| Событие | Когда | Параметры |
|---|---|---|
| `screen_view` | открыт экран | `screen_name`: home, charts, calendar, map, settings, add_record, edit_record, record_detail, records, achievements, achievement_detail, account, my_catalogs, link_account, auth, welcome, permissions, community_sharing, community_feed, feed_post, my_cheers, public_profile, share_cup, share_map, share_portrait, share_profile, app_update |
| `record_added` | сохранена новая запись | `drink`, `size`, `place_type` (id из каталога или `custom`), `currency`, `country`, `is_free` (0/1), `photo_count`, `rating`, `source` (home / calendar / map), `total_records` |
| `record_edited` / `record_deleted` | правка / удаление записи | — |
| `achievement_unlocked` | получено достижение (не при синхронизации с другого устройства) | `achievement_id` |
| `export_csv` | выгрузка CSV | `record_count` |
| `sign_up` / `login` | регистрация / вход | `method`: email, apple, google, guest |
| `guest_upgraded` | гость привязал аккаунт | `method` |
| `account_deleted` | аккаунт удалён | — |
| `community_joined` | создан публичный профиль (включено «Делиться в ленте» впервые; снятие паузы не считается) | — |
| `post_shared` | новая запись уходит в ленту | `photo_count`, `country` |
| `cheers_given` | нажато «Хочу попробовать» (отмена не считается) | — |
| `post_reported` | отправлена жалоба | `target` (post / profile), `reason` (spam, offensive, sexual, violence, notCoffee, other) |
| `card_shared` | карточка отправлена или сохранена (не просто открыта) | `card` (cup / map / portrait / profile) |

Свойства пользователя: `login_method`, `is_guest`, `records_bucket` (0, 1-9, 10-49, 50-199, 200+), `base_currency`, `home_country`. User ID — Firebase UID.

Никогда не отправляется: имя, email, заметки, названия мест, адреса, координаты.

## 1. Проверить, что события доходят (DebugView)

1. Xcode → Product → Scheme → Edit Scheme… → Run → Arguments → **Arguments Passed On Launch** → добавь `-FIRDebugEnabled`.
2. Запусти приложение на симуляторе или телефоне. В EEA / UK сначала разреши статистику (экран разрешений или Настройки → «Статистика использования»).
3. Firebase Console → проект geolocoffee → **Analytics → DebugView**. Через несколько секунд появятся `screen_view`, а после сохранения записи — `record_added` с параметрами.
4. Для обычных запусков аргумент можно выключить галочкой. В TestFlight / App Store он не попадает.

## 2. Кастомные измерения и метрики

Без этого GA4 хранит параметры, но не показывает их в отчётах.

Firebase Console → Analytics → **Custom definitions** (или analytics.google.com → Admin → Custom definitions) → Create:

**Измерения уровня события** (Scope: Event): `drink`, `size`, `place_type`, `currency`, `country`, `source`, `achievement_id`, `target`, `reason` (последние два — с C146).

**Метрики уровня события** (Scope: Event, Unit: Standard): `photo_count`, `rating`, `total_records`, `record_count`, `is_free`.

**Измерения уровня пользователя** (Scope: User): `login_method`, `is_guest`, `records_bucket`, `base_currency`, `home_country`.

`method` у `sign_up` / `login` — стандартный параметр GA4, заводить не нужно.

## 3. Сырые события в BigQuery

Даёт любой SQL по событиям: путь конкретного пользователя по UID, когорты, длительность сессий.

1. Firebase Console → ⚙️ Project settings → **Integrations** → BigQuery → **Link**.
2. Включи **Google Analytics**, выбери **Daily export** (streaming стоит денег и на старте не нужен).
3. Данные появятся на следующий день в датасете `analytics_<номер>`, таблицы `events_YYYYMMDD`.

Стоимость на нашем объёме — в пределах бесплатного уровня BigQuery (10 ГБ хранения и 1 ТБ запросов в месяц).

## 4. Firestore → BigQuery (все пользователи, независимо от согласия)

Записи всех пользователей для сводной статистики — то, что обещает абзац «Anonymous statistics from all records» в политике.

1. Firebase Console → **Extensions** → найди **Stream Firestore to BigQuery** (издатель Firebase) → Install.
2. Параметры:
   - **Collection path**: `users/{uid}/records`
   - **Wildcard column**: включить (появится колонка с uid)
   - **Dataset ID**: `firestore_export`, **Table ID**: `records`
   - **BigQuery location**: тот же регион ЕС, что у Firestore (посмотреть: Firestore → вкладка Data → вверху location)
3. Расширение ловит только новые изменения. Уже существующие записи загрузи один раз скриптом импорта (команда и параметры — в описании расширения, раздел «Import existing documents»; укажи collection group `records`). Если будет непонятно — пришли мне экран, разберём.

## 5. Дашборд в Looker Studio

1. lookerstudio.google.com → Create → Report.
2. Источник данных: **Google Analytics** (проще всего, сразу с измерениями из шага 2) или **BigQuery** → проект → `analytics_<номер>` / `firestore_export`.
3. Стартовый набор графиков:
   - активные пользователи по дням и неделям, возвраты (retention) через 1 / 7 / 30 дней;
   - `record_added` по дням с разбивкой по `source`;
   - воронка: `sign_up` → первая `record_added` → `total_records` ≥ 10;
   - топ `drink` и `country`;
   - экраны по числу просмотров.

## 6. App Privacy в App Store Connect

Приведи анкету в соответствие с `PrivacyInfo.xcprivacy` (там всё «Linked to user», отслеживания нет):

| Раздел | Тип данных | Цели |
|---|---|---|
| Contact Info | Email Address, Name | App Functionality |
| Identifiers | User ID | App Functionality, Analytics |
| Location | Precise Location | App Functionality |
| Location | **Coarse Location** (новое) | Analytics |
| User Content | Photos or Videos | App Functionality |
| User Content | Other User Content | App Functionality, **Analytics** (новое) |
| Usage Data | Product Interaction | Analytics |
| Diagnostics | Crash Data, Performance Data | App Functionality |

На вопрос «Used for tracking» везде — **No**.

## 7. Политика конфиденциальности

Текст обновлён в `web/privacy.html` (дата 8 December 2026). Выкладка — как в `docs/website.md`:

```bash
cd web && nvm use 22 && npx wrangler pages deploy . --project-name geolocoffee --branch main
```
