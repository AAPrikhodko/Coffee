# Firebase App Check

Код — `Features/App/Platform/CoffeeAppCheckProviderFactory.swift`, ставится в `CoffeeApp.init` до `FirebaseApp.configure()`.

| Сборка | Провайдер |
|---|---|
| Release (TestFlight, App Store) | App Attest; DeviceCheck, если устройство не поддерживает App Attest |
| Debug (симулятор и телефон из Xcode) | Debug provider: печатает токен в консоль Xcode |

Entitlement `com.apple.developer.devicecheck.appattest-environment = development` в `Coffee.entitlements`. Для TestFlight и App Store система сама использует production-окружение App Attest, менять значение не нужно.

## Настройка консолей (один раз)

### 1. Ключ DeviceCheck у Apple

1. developer.apple.com → Certificates, Identifiers & Profiles → **Keys** → «+».
2. Имя, например `GeoLoCoffee DeviceCheck`, галочка **DeviceCheck** → Continue → Register.
3. Скачай `.p8` (скачать можно только один раз) и запиши **Key ID**. Храни рядом с ключом Sign in with Apple (`docs/phase1-xcode-setup.md` § 2.4).

### 2. Регистрация в Firebase

Firebase Console → **App Check** → вкладка **Apps** → GeoLoCoffee (iOS):

1. **App Attest** → Register. Team ID: `V6X44Q6S77`. Token TTL оставить по умолчанию (1 час).
2. **DeviceCheck** → Register: загрузи `.p8`, укажи Key ID и Team ID `V6X44Q6S77`.

### 3. Отладочный токен

1. Запусти приложение из Xcode (Debug) на симуляторе.
2. В консоли Xcode найди строку `App Check debug token: '…'` и скопируй значение в кавычках.
3. Firebase Console → App Check → Apps → GeoLoCoffee → ⋮ → **Manage debug tokens** → Add debug token, имя например «Mac simulator».
4. Телефон, на который ставишь Debug-сборку из Xcode, печатает **свой** токен — добавь и его. Токен меняется после удаления приложения.

Токен — это пропуск в боевую базу, не публикуй его и не коммить.

## Включение защиты (Enforce) — последним шагом

До включения App Check только считает запросы и ничего не блокирует. Включать, когда на всех твоих устройствах стоит сборка с App Check (1.0 (2) или новее): сборка 1.0 (1) без App Check после включения перестанет работать.

1. Firebase Console → App Check → вкладка **APIs**.
2. По очереди **Cloud Firestore**, **Cloud Storage**, **Authentication**: посмотри метрики за последние дни — почти все запросы должны быть **Verified**. Unverified-запросы в этот момент — это старые сборки или чужие клиенты.
3. Нажми **Enforce** для каждого. Вступает в силу в течение ~15 минут.
4. Проверь приложение: вход, сохранение записи с фото, просмотр. Если что-то сломалось — кнопка **Unenforce** там же возвращает как было.

Облачные функции у нас срабатывают на события Firestore и Auth, а не вызываются из приложения, поэтому для них App Check не нужен.
