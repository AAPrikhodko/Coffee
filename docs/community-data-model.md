# Сообщество 1.1 — модель данных (C136)

План и решения — `phase-plan.md`, Phase 10, «План 1.1 — сообщество». Правила — `firestore.rules`, `storage.rules`; тесты правил — `functions/rules-tests/community.rules.test.ts` (`cd functions && npm run test:rules`, нужна Java для эмуляторов; 33 теста; Storage проверяется прямыми HTTP-запросами: SDK из тестовой библиотеки на Node 22 не дотягивает загрузку).

## Кто что может

| | Гость (анонимный вход) | Участник (аккаунт Apple / Google / почта) | Cloud Functions |
|---|---|---|---|
| Читать ленту и профили | да | да | да |
| Вступить в сообщество (публичный профиль), публиковать, Cheers | нет | да | — |
| Пожаловаться | да | да | — |
| Скрыть автора | да | да | — |
| Писать посты в `feed`, счётчики, модерацию | нет | нет | да (Admin SDK) |

Без входа (даже гостевого) не читается ничего.

## Firestore

### `publicProfiles/{uid}`
Появляется только после согласия поделиться (первая публикация или приглашение в карточке LIVE). Ника нет (решено 2026-12-14): нет подписок, упоминаний и поиска людей, а уникальный идентификатор нужен только для них.

| Поле | Кто пишет | Тип / ограничение |
|---|---|---|
| `displayName` | клиент | 1–60 символов; приложение собирает из профиля «Имя Ф.» (`CommunityDisplayName`), полная фамилия на сервер не уходит; не уникально |
| `avatarURL` | клиент | необязательно, `https://…`, ≤ 2000 |
| `countryCode` | клиент | ISO 3166-1 alpha-2 |
| `achievementIDs` | клиент | список ≤ 50 (ачивки считаются на устройстве) |
| `joinedAt`, `updatedAt` | клиент | `serverTimestamp()`; `joinedAt` не меняется |
| `stats` (`cups`, `countries`, `cities`, `places`) | функция | пересчитывается из записей, клиенту не доверяем (с 1.3 — очки) |
| `postCount`, `hiddenPostCount`, `postingSuspended` | функция | модерация |

**Вступление:** `set(publicProfiles/uid)`. **Изменение** имени, аватара, страны, ачивок — `update` (приложение синхронизирует при изменении личного профиля). **Выход** (переключатель «Публичный профиль» в Настройках): `delete(publicProfiles/uid)`; посты снимает функция.

### `feed/{postID}` — пишет только функция `syncFeedPost` (C140)
`postID` = id исходной записи. Поля (план C140): `authorID`, `authorDisplayName`, `authorAvatarURL`, `authorCountryCode`, `drinkTypeID` (+ `drinkName`/`drinkEmoji` для своих напитков), `drinkSizeID`, `price` (нет при `hidePrice`), `rating`, `review`, `place` (`name`, `cityName`, `countryCode`, `mapItemID`, `placeTypeID`, без координат и адреса до решения по картам кофеен), `photoURLs` (публичные копии, нет при `hidePhotos`), `drankAt`, `createdAt`, `cheersCount`, `reportCount`, `status` (`pending` → `visible` / `hidden` / `rejected`).

Читать: пост со `status == "visible"` — любой вошедший; свой — всегда. Запрос ленты обязан фильтровать `status == "visible"` (иначе правила отклонят весь запрос).

### `feed/{postID}/cheers/{uid}` → `{ createdAt }`
Один Cheers на человека на пост. Только участник (есть `publicProfiles/{uid}`), только за себя, только видимый пост, не на свой. `cheersCount` пересчитывает функция `syncCheers` (count-запрос), она же обновляет `stats.cheers` автора (сумма по видимым постам). Автор видит, кто поставил (читать cheers может любой вошедший).

### `reports/{targetType}_{targetID}_{reporterID}`
`{ reporterID, targetType: "post" | "profile", targetID, authorID, reason, createdAt }`, `reason` ∈ `spam`, `offensive`, `sexual`, `violence`, `notCoffee`, `other`. Только создание; читать нельзя никому, кроме консоли и функций. Автор сверяется с постом или профилем, на себя пожаловаться нельзя, один человек — одна жалоба на цель.

### `hiddenPosts/{postID}`
`{ authorID, hiddenReason, reportCount, savedAt }` — скрытый пост, который сейчас снят из ленты (C159). Пишет только функция при удалении поста со `status == "hidden"`; при новой публикации той же записи пост создаётся скрытым, отметка удаляется. Правилами закрыта для всех; удаляется вместе с аккаунтом автора.

### `users/{uid}/blocks/{blockedID}` → `{ createdAt }`
«Скрыть автора». Видит только владелец, лента фильтрует на клиенте.

### `users/{uid}/records/{id}.share`
`{ enabled: Bool, review?: String ≤ 500, hidePrice?: Bool, hidePhotos?: Bool }`. В 1.1 приложение пишет только `enabled` (решено 2026-12-14: в мастере записи ничего не добавляем; отдельного управления постом в карточке нет; «Убрать мои посты из ленты» в Настройках — через `postsClearedAt` в публичном профиле, C139). Сервер (C140) публикует запись, если автор — участник, запись создана после `joinedAt` и после `postsClearedAt`, и `share.enabled` не равно `false`. Пост: id `{uid}_{recordID}`; служебные поля `recordCreatedAt`, `photoPaths` (копии в `feed/`), `photoSources` (пути фото записи, без токенов), `updatedAt`; `review`, `hidePrice`, `hidePhotos` правила допускают на будущее. Нет поля — запись никогда не публиковалась. Сохранять поле может и гость (ничего не произойдёт, пока он не участник), публикует функция только для участника без `postingSuspended`.

## Storage

- `feed/{postID}_{photoID}.jpg` — уменьшенные публичные копии фото после проверки SafeSearch. Читают все вошедшие, пишет только функция.
- `users/{uid}/…` — как раньше, только владелец. Аватар профиля в ленте — download URL из `users/{uid}/avatar/`, по URL с токеном он открывается без правил.

## Индексы (добавить в C141)

- `feed`: `status ==` + `createdAt desc` — лента.
- `feed`: `authorID ==` + `status ==` + `createdAt desc` — посты в профиле (C143).
