# Phase 1 — Ручная настройка Xcode

Этот документ — чек-лист всего, что нужно сделать руками в GUI (Xcode и Firebase Console) перед тем, как писать код для Phase 1 (Welcome → Auth → App entry → Tests). Всё остальное агент сделает сам через правки `project.pbxproj` и исходников.

Шаги выполняются **по порядку, сверху вниз**. Делаются один раз на машину / один раз в репозиторий.

> **Deployment target:** iOS 18.2 (Xcode 16+). Swift 5.9+.
> **Bundle ID:** `com.andreidev.Coffee` (уже установлен).
> **Firebase project:** `geolocoffee` (`GoogleService-Info.plist` уже в репозитории).

> **Правило для UI-терминов:** названия кнопок, меню, полей ввода и других элементов интерфейса Xcode и Firebase Console оставлены на английском, как они видны на экране. Пояснения — на русском.

---

## 1. Swift Package Manager — зависимости

Firebase iOS SDK уже подключён к проекту. Нужно:

- добавить **два новых продукта** из уже подключённого пакета `firebase-ios-sdk`,
- добавить **Google Sign-In** как новый пакет,
- добавить **SnapshotTesting** в test target (его создадим в шаге 5).

### 1.1 Добавить продукты из существующего firebase-ios-sdk

1. Открой `Coffee.xcodeproj` в Xcode.
2. Слева в Project Navigator выбери синюю иконку проекта **Coffee**.
3. В средней колонке выбери target **Coffee**.
4. Открой вкладку **General**.
5. Прокрути до секции **Frameworks, Libraries, and Embedded Content**.
6. Нажми **+** прямо под списком уже добавленных фреймворков.
7. В открывшемся диалоге **Choose frameworks and libraries to add** в поле поиска сверху введи `firebase-ios-sdk`. Появятся все продукты этого пакета.
8. Отметь галочками:
   - `FirebaseCrashlytics`
   - `FirebaseRemoteConfig`
9. Нажми **Add**.

> Если по какой-то причине в списке этих продуктов нет, воспользуйся альтернативным путём: меню **File → Add Package Dependencies…**, найди уже добавленный `firebase-ios-sdk` (будет в разделе "existing packages"), поставь галочки на двух новых продуктах.

### 1.2 Настроить run script для Crashlytics

Crashlytics требует отдельную build phase, которая автоматически загружает dSYM-символы на сервер Firebase при каждой сборке.

1. Target **Coffee** → вкладка **Build Phases**.
2. Нажми **+** в левом верхнем углу списка фаз → **New Run Script Phase**.
3. Переименуй новую фазу в **Crashlytics** (двойной клик на заголовке).
4. Раскрой её и в текстовое поле со скриптом вставь **одну строку**:
   ```bash
   "${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
   ```
5. Раскрой секцию **Input Files**. Нужно добавить **ровно три отдельные записи** — каждый раз нажимай **+** и вставляй **одну строку**:

   Запись 1:
   ```
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Resources/DWARF/${TARGET_NAME}
   ```

   Запись 2:
   ```
   $(TARGET_BUILD_DIR)/$(INFOPLIST_PATH)
   ```

   Запись 3:
   ```
   $(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/GoogleService-Info.plist
   ```

   > ⚠️ Частая ошибка: вставить все три пути одним блоком в одну строку. Должно быть именно **три раздельные записи** в таблице Input Files. Третья запись нужна, чтобы Crashlytics-скрипт корректно читал `GOOGLE_APP_ID` из бандла — без неё сборка упадёт с `error: Could not get GOOGLE_APP_ID in Google Services file from build environment`.

6. Перетащи новую фазу **в самый низ** списка Build Phases (она должна идти последней, после "Embed Foundation Extensions").
7. Сними галочку с **Based on dependency analysis**, чтобы фаза всегда выполнялась на release-сборках.

### 1.3 Добавить пакет Google Sign-In

1. Меню **File → Add Package Dependencies…**
2. В поле поиска вверху справа вставь URL: `https://github.com/google/GoogleSignIn-iOS`
3. В **Dependency Rule** выбери **Up to Next Major Version** → `8.0.0`.
4. Нажми **Add Package**.
5. В появившемся диалоге **Choose Package Products for GoogleSignIn-iOS** отметь target **Coffee** для продуктов:
   - `GoogleSignIn`
   - `GoogleSignInSwift`
6. Нажми **Add Package**.

### 1.4 Добавить SnapshotTesting (только для test target)

Делается **после** того, как в шаге 5 будет создан test target. Порядок действий:

1. Меню **File → Add Package Dependencies…**
2. URL: `https://github.com/pointfreeco/swift-snapshot-testing`
3. **Dependency Rule** → **Up to Next Major Version** → `1.17.0`.
4. **Add Package**.
5. В диалоге выбора продуктов добавь `SnapshotTesting` **только к target `CoffeeTests`** (не к основному app target!).

---

## 2. Signing & Capabilities

### 2.1 Apple Developer team

1. Target **Coffee** → вкладка **Signing & Capabilities**.
2. В поле **Team** выбери свою команду Apple Developer.
3. **Automatically manage signing** оставь включённым (галочка).

### 2.2 Sign in with Apple

1. Всё так же во вкладке **Signing & Capabilities** нажми **+ Capability** (кнопка слева вверху списка).
2. В открывшемся окне найди **Sign in with Apple** и сделай двойной клик по строке.
3. Xcode автоматически создаст файл `Coffee.entitlements` и добавит в него запись `com.apple.developer.applesignin = Default`.

> Это единственная capability, которая нужна для Phase 1. Push Notifications, Background Modes, Associated Domains будем добавлять позже.

### 2.3 Проверка entitlements

После шага 2.2 в Project Navigator слева появится новый файл `Coffee.entitlements`. Открой его — содержимое должно быть таким:

```xml
<key>com.apple.developer.applesignin</key>
<array>
    <string>Default</string>
</array>
```

> **Важно:** не коммить никакие provisioning-профили. В репо должен попасть только файл `.entitlements`.

### 2.4 Артефакты Apple Developer Program

Аккаунт оформлен 2026-11-13 как Individual на грузинский Apple ID `appprand@icloud.com`. Personal Team `SWG2DG249T` (российский `prand85@icloud.com`) больше не используется — приложение, подписанное ей, нужно удалить с устройства перед установкой новой сборки, иначе установка падает с `MismatchedApplicationIdentifierEntitlement`.

| Что | Значение |
|---|---|
| Team ID | `V6X44Q6S77` (прописан в `project.pbxproj`) |
| App ID | `com.andreidev.Coffee`, capability Sign In with Apple |
| Services ID (для Firebase) | `com.andreidev.Coffee.firebase`, return URL `https://geolocoffee.firebaseapp.com/__/auth/handler` |
| Ключ SIWA | Key ID `FS4XVFYGFS`, файл `AuthKey_FS4XVFYGFS.p8` лежит в `~/Devprojects/` вне любого репозитория. Скачивается один раз — при потере отзывать и создавать новый |
| Firebase → Authentication → Apple | Services ID + Team ID + Key ID + содержимое `.p8` |
| App Store Connect | приложение **GeoLoCoffee**, SKU `geolocoffee-ios-v1` |

> Содержимое `.p8` никогда не коммитить и не вставлять в чаты.

---

## 3. GoogleService-Info.plist и URL scheme

Для Google Sign-In нужен **iOS OAuth client ID**, зарегистрированный в Firebase. Текущий `GoogleService-Info.plist` в репо **ещё не содержит** клиента для Sign-In — его нужно добавить.

### 3.1 Включить Google Sign-In в Firebase Console

1. Открой <https://console.firebase.google.com/project/geolocoffee/authentication/providers>.
2. В списке провайдеров найди **Google**, нажми на строку.
3. Переключи тумблер в положение **Enable**.
4. Заполни:
   - **Public-facing name for project**: например, `GeoLoCoffee`.
   - **Support email**: свой email.
5. Нажми **Save**.

### 3.2 Скачать обновлённый GoogleService-Info.plist

1. Firebase Console → иконка шестерёнки слева вверху → **Project settings**.
2. Прокрути до секции **Your apps** → выбери iOS-приложение.
3. Нажми **GoogleService-Info.plist** — файл скачается.
4. Замени файл в корне репо: `/GoogleService-Info.plist`.

   Новый файл обязан содержать ключи `CLIENT_ID` и `REVERSED_CLIENT_ID`. Проверь в терминале:
   ```bash
   grep -E "CLIENT_ID|REVERSED_CLIENT_ID" GoogleService-Info.plist
   ```
   В выводе должны быть обе строки с непустыми значениями.

### 3.3 Добавить URL scheme с REVERSED_CLIENT_ID

1. Target **Coffee** → вкладка **Info** → раскрой секцию **URL Types** (если её нет — нажми **+** внизу таблицы Custom iOS Target Properties и выбери URL Types).
2. Нажми **+** внутри блока URL Types — появится новая строка.
3. **Identifier**: оставь пустым или впиши `com.googleusercontent.apps` (необязательно, только для ориентировки).
4. **URL Schemes**: вставь значение `REVERSED_CLIENT_ID` из `GoogleService-Info.plist` (оно выглядит как `com.googleusercontent.apps.40343758868-xxxxx`).
5. **Role**: оставь **Editor**. **Icon**: оставь пустым.

---

## 4. Privacy Manifest (`PrivacyInfo.xcprivacy`)

App Store требует privacy manifest при ревью. Создаём базовую версию сейчас, расширять будем по мере появления новых API (фото, локация, уведомления).

### 4.1 Создать файл

1. Правый клик на корневую группу **Coffee** в Project Navigator → **New File from Template…**
2. В поле поиска вверху справа введи **App Privacy**. Выбери **App Privacy File**.
3. Нажми **Next**. Имя файла оставь `PrivacyInfo.xcprivacy`. Сохрани в корень проекта.
4. В диалоге сохранения проверь, что внизу в **Targets** стоит галочка напротив **Coffee**.

### 4.2 Базовое содержимое (Phase 1)

Правый клик на файле `PrivacyInfo.xcprivacy` → **Open As → Source Code**. Замени всё содержимое на:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>NSPrivacyTracking</key>
    <false/>
    <key>NSPrivacyTrackingDomains</key>
    <array/>
    <key>NSPrivacyCollectedDataTypes</key>
    <array>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeEmailAddress</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeName</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeUserID</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
    </array>
    <key>NSPrivacyAccessedAPITypes</key>
    <array>
        <dict>
            <key>NSPrivacyAccessedAPIType</key>
            <string>NSPrivacyAccessedAPICategoryUserDefaults</string>
            <key>NSPrivacyAccessedAPITypeReasons</key>
            <array>
                <string>CA92.1</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
```

Этот baseline будем расширять в следующих фазах (location — Phase 5, фото — Phase 8, уведомления — позже).

---

## 5. Test target

В репозитории пока нет test target. Он нужен для unit-тестов (`C17`) и SnapshotTesting.

### 5.1 Создать target

1. Меню **File → New → Target…**
2. В верхней вкладке iOS выбери **Unit Testing Bundle**. Нажми **Next**.
3. **Product Name**: `CoffeeTests`.
4. **Target to be Tested**: `Coffee` (выбери из выпадающего списка).
5. **Team**: та же, что у основного приложения.
6. **Language**: **Swift**.
7. **Testing System**: **XCTest** (позже, при миграции на Swift Testing, поменяем, пока остаёмся на XCTest).
8. Нажми **Finish**.

### 5.2 Подключить SnapshotTesting

Теперь, когда target существует, вернись к шагу **1.4** и выполни его.

### 5.3 Структура папок

Xcode создаст папку `CoffeeTests/` в корне репо с одним заглушечным файлом. Дальнейшую организацию агент сделает сам по мере наполнения:
```
CoffeeTests/
├── Unit/
│   └── Auth/
├── Snapshots/
│   └── DesignSystem/
└── Support/
    └── TestHelpers.swift
```

---

## 6. Firebase Emulator Suite (локальная разработка)

Этот шаг **опционален для повседневной работы**, но рекомендуется выполнить **до C11** (FirebaseAuthService), чтобы не дёргать production-базу при итерациях.

### 6.1 Установить Firebase CLI

В терминале, из любой папки:

```bash
curl -sL https://firebase.tools | bash
firebase login
firebase use geolocoffee
```

### 6.2 Инициализировать конфиг эмулятора

Из корня репо:

```bash
firebase init emulators
```

В интерактивном мастере выбери пробелом (галочкой):
- **Auth Emulator** (порт по умолчанию 9099)
- **Firestore Emulator** (порт 8080)
- **Storage Emulator** (порт 9199)
- **Emulator UI** на порту 4000

Всё остальное оставь по умолчанию. Сгенерированные `firebase.json` и `.firebaserc` закоммить в репо.

### 6.3 Запуск эмуляторов

```bash
firebase emulators:start
```

Подключение приложения к эмуляторам агент сделает в коде в C11, через `#if DEBUG` внутри `FirebaseConfigurator`.

---

## 7. Чек-лист проверки

После выполнения шагов 1–5 пройдись по списку:

- [ ] `xcodebuild -scheme Coffee -destination 'generic/platform=iOS Simulator' build` выполняется без ошибок.
- [ ] В Project Navigator виден файл `Coffee.entitlements` с записью `com.apple.developer.applesignin = Default`.
- [ ] Target **Coffee** → **Frameworks, Libraries, and Embedded Content** содержит `FirebaseCrashlytics`, `FirebaseRemoteConfig`, `GoogleSignIn`, `GoogleSignInSwift`.
- [ ] Файл `GoogleService-Info.plist` содержит непустые `CLIENT_ID` и `REVERSED_CLIENT_ID`.
- [ ] В **Info → URL Types** есть запись с URL scheme = значение `REVERSED_CLIENT_ID`.
- [ ] Target **CoffeeTests** создан и собирается пустым.
- [ ] Target **CoffeeTests** линкует `SnapshotTesting`.
- [ ] В корне проекта лежит `PrivacyInfo.xcprivacy` с содержимым из шага 4.2.

Когда все пункты отмечены — напиши агенту «готово», и мы переходим к C8.

---

## 8. Что **не** делаем в этой фазе

Для памяти, чтобы не включать лишнего сейчас:

- **Push Notifications** capability — C14 или Phase 3 (напоминания).
- **Background Modes** — Phase 5 (фоновая локация, если будем делать геофенсы).
- **Associated Domains** — Phase 10 (deep links / universal links).
- **HealthKit** — не планируется.
- **App Groups** — Phase 12 (виджеты).
- **In-App Purchase** — Phase 9 (Premium через RevenueCat).
- **Camera / Photo Library usage descriptions** — Phase 8 (прикрепление фото к записям).
