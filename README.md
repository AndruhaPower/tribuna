# Tribuna

Спорт, который слушают. iOS-приложение, в котором болельщик следит за счётом своих команд и тут же слушает спортивное радио и подкасты, не переключаясь между сервисами.

## Скриншоты

Реальные экраны релизной сборки (симулятор, 2026-11-30) — они же для App Store Connect, см. [docs/app-review.md](docs/app-review.md).

| Сегодня | Матч | Эфир | Подкасты | Плеер |
|---|---|---|---|---|
| <img src="docs/screenshots/iphone/1-today.png" width="160"> | <img src="docs/screenshots/iphone/2-match.png" width="160"> | <img src="docs/screenshots/iphone/3-radio.png" width="160"> | <img src="docs/screenshots/iphone/4-podcasts.png" width="160"> | <img src="docs/screenshots/iphone/5-player.png" width="160"> |
| <img src="docs/screenshots/ipad/1-today.png" width="160"> | <img src="docs/screenshots/ipad/2-match.png" width="160"> | <img src="docs/screenshots/ipad/3-radio.png" width="160"> | <img src="docs/screenshots/ipad/4-podcasts.png" width="160"> | <img src="docs/screenshots/ipad/5-player.png" width="160"> |

Первая строка — iPhone 6,9″ (1320×2868), вторая — iPad 13″ (2064×2752). Переснять: `./generate`, сборка Release на симуляторе, `xcrun simctl status_bar <id> override --time 9:41 --batteryState charged --batteryLevel 100`, затем `xcrun simctl io <id> screenshot docs/screenshots/<устройство>/<n>-<экран>.png`.

## Установка

Нужны Xcode 26 и [mise](https://mise.jdx.dev) (`brew install mise`). Tuist ставится сам, версия закреплена в `mise.toml`. `.xcodeproj` и `.xcworkspace` генерируются и в git не хранятся.

### В симуляторе

```bash
./generate
```

```bash
open Tribuna.xcworkspace
```

В Xcode — схема `Tribuna`, симулятор iPhone или iPad, Run.

### На свой iPhone

1. Xcode → Settings → Accounts: войти своим Apple ID (бесплатный подойдёт).
2. iPhone подключить кабелем, «Доверять этому компьютеру», включить «Настройки → Конфиденциальность и безопасность → Режим разработчика».
3. Запустить:

```bash
./install-iphone
```

Если в связке ключей несколько команд, скрипт их перечислит; тогда `TEAM=<Team ID> ./install-iphone`. Несколько телефонов — `DEVICE=<UDID>`. С бесплатным Apple ID приложение работает 7 дней, потом скрипт запускается снова. Первый запуск на телефоне: «Настройки → Основные → VPN и управление устройством» → доверять разработчику.

Сборка ставится с Bundle ID `com.tribuna.app.<TEAM>` и без платных capabilities (iCloud, Keychain-группы) — так она ставится и с бесплатным Apple ID (D32, D35). Сборка для App Store — Bundle ID `com.tribuna.app`, команда D53MGF5HR8.

### Фичи следующих обновлений

Фичи 1.1 и 1.2 живут в своих ветках под флагами сборки (D39) и в `main` не влиты. Собрать с фичей — переключиться на ветку и передать флаг:

```bash
git checkout feature/widget-today && TUIST_FEATURES=widget ./generate
```

```bash
git checkout feature/profile-v2 && TUIST_FEATURES=profile2 ./generate
```

С `./install-iphone` так же: `TUIST_FEATURES=widget ./install-iphone`. Без переменной флагов нет — сборка такая же, как в `main`.

## Возможности MVP

| Раздел | Что делает пользователь |
|---|---|
| Сегодня | Видит футбольные матчи (топ-лиги Европы, ЛЧ) по дням: счёт, статус, таблицы |
| Закладки | Сохраняет матчи и получает напоминание за 15 минут до начала |
| Эфир | Слушает спортивное радио в фоне и на экране блокировки |
| Подкасты | Подписывается, скачивает выпуски, слушает офлайн |
| Профиль | Только на устройстве: имя и фото, без почты и сервера (D44); закладки и подписки — через iCloud |

iPhone и iPad (на iPad — колонкой по центру, D45). Возможности iOS: фоновое аудио, фоновые загрузки выпусков, фоновое обновление лент подписок, локальные напоминания, iCloud KVS (закладки, подписки и «Только по Wi-Fi» на всех iPhone), Keychain (профиль), камера и галерея для фото профиля, приблизительная геопозиция («Где посмотреть рядом» — спорт-бары через Apple Maps). Заведены и включаются правкой в `Project.swift` (D38): пуши и события Mindbox — по endpoint, вход через Apple — флагом `signInWithApple`.

## Ветки

| Ветка | Что в ней | Состояние |
|---|---|---|
| `main` | Версия 1.0 для App Store | Материалы ревью — [docs/app-review.md](docs/app-review.md) |
| `feature/widget-today` | 1.1 — виджет «Сегодня», флаг `widget` | Не влита в `main`, ждёт выпуска 1.1 |
| `feature/profile-v2` | 1.2 — профиль по макету, флаг `profile2` | Не влита в `main`, ждёт выпуска 1.2; `main` влит 2026-11-30 (D44) |

Выпуск фичи: влить ветку в `main` и поставить флаг по умолчанию в `Project.swift` — `Environment.features.getString(default: "widget")` (обе — `"widget,profile2"`). Через обновление `#if` удаляем. Подробности — в `docs/releases/<версия>.md` внутри ветки.

### 1.1 — виджет «Сегодня» (`feature/widget-today`, D40)

Коммиты:
- `c1dea36` Виджет «Сегодня» под флагом FEATURE_WIDGET (1.1, D40)
- `c0c28be` Виджет: маленький размер — турнир, команды и время столбиком (D40)

Что в сборке: таргет `TribunaWidget` (WidgetKit + SwiftUI). Маленький виджет — ближайший или идущий матч, средний — до трёх матчей, на экране блокировки — один матч строкой. Закладки — первыми (через App Group `group.com.tribuna.app`, только в сборке `com.tribuna.app`). Нажатие открывает карточку матча (`tribuna://match/<id>`).

**Что нового (App Store Connect):**

> Виджет «Сегодня» на домашнем экране и экране блокировки: ближайшие матчи, счёт и статус «в эфире» — без открытия приложения. Матчи из закладок — первыми.

**Для App Review:** скриншот виджета на домашнем экране; в заметке ревьюеру — как добавить виджет: долгое нажатие на домашний экран → «+» → Tribuna. В Developer-портале — App Group `group.com.tribuna.app` для `com.tribuna.app` и `com.tribuna.app.TodayWidget` (автоподпись Xcode создаёт сама).

### 1.2 — профиль по макету (`feature/profile-v2`, D41)

Коммиты:
- `156a7da` Профиль по макету под флагом FEATURE_PROFILE2 (1.2, D41)
- `1142d8d` Слить main в профиль 1.2: локальный профиль (D44) — смена имени в `LocalAccount`, без «Выйти»

Что в сборке: «Уведомления» — «Начало событий» (напоминание за 15 минут по закладкам) и «Новые выпуски» (локальное уведомление из фонового обновления лент); «Турниры в ленте» — скрытые турниры не показываются на «Сегодня»; «О приложении и источниках данных» — версия, источники, лицензии; смена имени нажатием на имя. Настройки — `UserDefaults` + iCloud KVS, без сервера.

**Что нового (App Store Connect):**

> Профиль стал удобнее: уведомления о начале матчей из закладок и о новых выпусках ваших подкастов, выбор турниров для ленты «Сегодня» и раздел «О приложении» с источниками данных. Имя в профиле теперь можно изменить.

**Для App Review:** скриншот профиля с «Уведомлениями»; в заметке ревьюеру — включение переключателя показывает запрос уведомлений. До выпуска — дополнить [политику конфиденциальности](docs/privacy-policy.md): локальные уведомления о новых выпусках и хранение настроек в iCloud.

## Источники данных

| API | Что берём | Доступ |
|---|---|---|
| [football-data.org](https://www.football-data.org) | Матчи, счёт, таблицы: 12 турниров, включая АПЛ и ЛЧ | Бесплатный ключ, ~10 запросов/мин |
| Радиопотоки (8 российских станций, каталог в Supabase) | Прямые https-потоки | Открытые потоки вещателей |
| RSS-ленты подкастов (podster.fm, mave.digital) | Русские подкасты, выпуски, mp3, обложки из самих лент | Без ключа |
| Supabase (`tribuna_db`) | Каталоги матчей, станций и подкастов; данных пользователей нет (D44) | Свой бэкенд |

Ограничения: футбольный счёт приходит с задержкой, названия команд переводим сами.

Ключ football-data.org не должен попадать в приложение: лимит общий на ключ, поэтому футбольные данные отдаёт бэкенд.

## Структура репозитория

```
Tribuna/                Приложение: AppDelegate, SceneDelegate, таб-бар
Features/Feature<Имя>/  Модуль на каждую фичу
Core/CoreDomain/        Модели и протоколы (без зависимостей)
Core/CoreRepositories/  Реализации: Supabase (PostgREST), профиль, закладки, iCloud; зависит только приложение
Core/CoreUI/            Общий UI (в т.ч. StatusCell — загрузка/пусто/ошибка)
supabase/               Бэкенд: миграции и Edge Function sync-football — см. supabase/README.md
Project.swift           Манифест Tuist (все модули)
Tuist/Package.swift     Внешние зависимости (SnapKit, supabase-swift; Mindbox — до договора, D36)
generate                Генерация проекта
licenses                Пересборка «Настройки → Tribuna → Лицензии» (D47)
docs/decisions.md       Журнал решений и грабли — читать перед работой
docs/design/            Макеты MVP (PNG, @2x)
docs/screenshots/       Скриншоты для App Store: iphone/ (6,9″), ipad/ (13″)
TRIBUNA.pdf             Концепт MVP
tribuna_api_check.py    Проверка бесплатных API
tribuna_api_report/     Результат проверки от 18.11.2026
```

## Архитектура

UIKit + SnapKit, iOS 16+, Swift 6, Tuist, модуль на каждую фичу. Подробности и причины — в [docs/decisions.md](docs/decisions.md).
