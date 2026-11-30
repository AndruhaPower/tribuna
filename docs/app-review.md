# Материалы для App Review — Tribuna 1.0

Чек-лист приёмки, п. 12. Тексты описывают то, что есть в сборке 1.0: футбол, радио, подкасты, «Где посмотреть рядом», профиль только на устройстве (D44), iPhone и iPad (D45). Без НХЛ, гербов, входа через Apple и Mindbox (D34, D38).

## Перед выгрузкой — блокеры

- [x] **Иконка приложения** — «Т» с мячом (D42), временная до иконки от дизайна.
- [ ] **Политика конфиденциальности на публичном URL.** Черновик — [privacy-policy.md](privacy-policy.md): заполнить дату, разработчика и контактный email, опубликовать, вписать URL в App Store Connect (App Information → Privacy Policy URL).
- [x] **Скриншоты iPhone 6,9″** — [docs/screenshots/iphone/](screenshots/iphone/), 1320×2868: «Сегодня», карточка матча, «Эфир», «Подкасты», плеер подкаста. Сняты 2026-11-30 в симуляторе iPhone 17 Pro Max с релизной сборки `main` (9ad1e16), статус-строка 9:41.
- [x] **Скриншоты iPad 13″** — [docs/screenshots/ipad/](screenshots/ipad/), 2064×2752: те же экраны, колонка по центру (D45). Симулятор iPad Pro 13″ (M5).
- [ ] **Письма-разрешения радиостанций** — подготовить заранее, по 5.2.3 Apple может их запросить (D34).
- [ ] **App Privacy** в App Store Connect — «Data Not Collected»: по `PrivacyInfo.xcprivacy` (`NSPrivacyCollectedDataTypes` пуст, D44) профиль, фото, закладки и подписки не покидают устройство и iCloud пользователя; трекинга нет. С Mindbox (D38) — пересмотреть.
- [ ] **Sign-In Information** в App Review Information — снять галочку «Sign-in required»: аккаунта нет, демо-доступ не нужен.

## Метаданные

| Поле | Значение |
|---|---|
| Название | Tribuna *(или новое имя — см. риск бренда tribuna.com, D34)* |
| Подзаголовок (30) | Счёт, радио и подкасты |
| Категория | Спорт; дополнительная — Музыка |
| Возраст | 4+ |
| Ключевые слова (100) | футбол,счёт,матчи,лига чемпионов,апл,радио,подкасты,спорт,таблица,напоминание |

**Описание:**

> Tribuna — счёт матчей и спортивный звук в одном приложении.
>
> • Сегодня: матчи топ-лиг Европы и Лиги чемпионов по дням — время, счёт, статус и таблица турнира.
> • Закладки и напоминание за 15 минут до начала матча.
> • Где посмотреть рядом: спорт-бары поблизости в Картах — прямо из карточки матча.
> • Эфир: разговорные и новостные радиостанции — в фоне и на экране блокировки.
> • Подкасты: русскоязычные спортивные подкасты — подписка, новые выпуски, загрузка и прослушивание без интернета, продолжение с того же места.
> • Профиль без регистрации: имя и фото хранятся только на вашем устройстве, закладки и подписки — на всех ваших iPhone и iPad через iCloud.
>
> Данные о матчах — football-data.org.

## Заметка для ревьюера (App Review Information → Notes)

> Tribuna shows football scores and fixtures, streams public radio stations and plays sports podcasts. It works on iPhone and iPad.
>
> **No account or sign-in.** There is no registration, email or password. Bookmarks, reminders, podcast subscriptions and downloads ask to create a local profile: tap «Создать профиль», the name is optional. The profile is stored only on this device (Keychain); bookmarks and subscriptions sync through the user's own iCloud. Nothing about the user is sent to our server.
>
> **Walkthrough:**
> 1. «Сегодня» (Today): pick a day, open a match — score, status, league table. Tap «Напомнить» (Remind) on an upcoming match: create the local profile when asked, then the notification permission prompt appears; a local notification arrives 15 minutes before kick-off.
> 2. In the match screen tap the location button in the header, «Где посмотреть рядом» (Where to watch nearby): the location permission prompt appears (when in use, approximate). The app finds sports bars nearby with Apple Maps (MKLocalSearch); tap a place to open walking directions in Maps. Coordinates go only to Apple Maps and are not stored.
> 3. «Эфир» (Radio): play any station; audio continues in background and on the lock screen.
> 4. «Подкасты» (Podcasts): subscribe to a podcast and download an episode; downloads continue in background and play offline.
> 5. «Профиль» (Profile): tap the avatar circle to take a profile photo with the camera (permission prompt) or pick one in the system photo picker (no library permission needed). «Удалить профиль» (Delete profile) erases the profile, photo, bookmarks, subscriptions, listening history and downloads on the device and the copy in the user's iCloud.
>
> **Content rights:**
> - Match data comes from the football-data.org API (free tier). Attribution "Football data provided by the Football-Data.org API" is shown at the bottom of the Today screen, as their terms require. Requests to the API are made by our backend; no API key is shipped in the app. Club crests and league logos are not used.
> - Radio: publicly available streams that broadcasters publish on their own websites (https). Stations with sports-broadcast rights restrictions are excluded.
> - Podcasts: public RSS feeds of the publishers; artwork comes from the feeds; audio is streamed or downloaded from the publishers' own links for offline listening, never re-hosted.

## Что нового (1.0)

> Первая версия.
