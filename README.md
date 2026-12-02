# AniTV

Нативный клиент **Apple TV (tvOS)** для [AniLiberty](https://aniliberty.top) — открытый,
неофициальный проект, написанный на SwiftUI со строгой конкурентностью Swift 6.

> **AniTV не связан с AniLiberty и не является официальным клиентом сервиса.**
> Название проекта, bundle identifier и оформление не претендуют на роль официального продукта
> сервиса. AniTV не продаётся, не содержит платных подписок и не даёт никаких привилегий в
> сервисе — это обычный просмотрщик поверх публичного HTTP API.

## Содержание

- [Что это](#что-это)
- [Статус проекта](#статус-проекта)
- [Скриншоты](#скриншоты)
- [Требования](#требования)
- [Сборка и запуск](#сборка-и-запуск)
- [Тесты](#тесты)
- [Структура репозитория](#структура-репозитория)
- [Участие в разработке](#участие-в-разработке)
- [Лицензия](#лицензия)

## Что это

AniTV — клиент для просмотра аниме с AniLiberty на Apple TV. Цели проекта:

- **Нативный UI по гайдлайнам Apple.** SwiftUI, системный sidebar и NavigationStack, focus engine,
  Liquid Glass (`glassEffect`, `GlassEffectContainer`) без самодельных блюров.
- **Воспроизведение через системный плеер.** `AVPlayerViewController` с `externalMetadata`,
  таймкодами опенинга/эндинга и сохранением места просмотра.
- **Своя медиатека и общий прогресс.** «Продолжить просмотр» из локальной истории, избранное и
  коллекции аккаунта, а прогресс просмотра синхронизируется с сервисом и подтягивается с других
  устройств — отключаемым переключателем в «Настройках».
- **Без сторонних зависимостей.** Сетевой слой, кэш изображений и работа с HLS написаны на
  Foundation/AVFoundation. Список зависимостей в `Package.swift` пуст.
- **Публичный код без секретов.** Токен сессии живёт только в Keychain пользователя, в
  репозитории нет ключей, профилей и подписей.
- **Только публичный API.** Никакого обхода геоблокировок, рекламы и защиты контента.

### Статус проекта

Проект в активной разработке: сборочный пайплайн и ядро `AniLibertyKit` готовы и покрыты
тестами, навигация переехала на системный sidebar, основные сценарии (главная, расписание,
карточка релиза, плеер, каталог, медиатека, профиль) проходят **UI-тесты на симуляторе tvOS**.
С 2026-11-27 у проекта **платная команда Apple Developer** (ADR 0033), и сборки уходят
тестировщикам через **TestFlight** — последняя на момент обновления README: `202612021007`.
Порядок выпуска — `docs/RELEASE.md` и `scripts/release-testflight.sh`. Локальная установка на
приставку тоже возможна (`docs/INSTALL_DEVICE.md`), но профили теперь живут год, а не семь дней.
Статус в таблице отражает то, что лежит в репозитории сейчас, а не планы.

Обозначения: ✅ проверено командой · 🚧 код есть, нужна доработка или проверка на устройстве ·
📋 запланировано · 💡 идея, отложена (обоснование — `docs/PROJECT_MEMORY.md`) · ❓ не проверено

| Возможность | Статус | Где живёт |
| --- | --- | --- |
| Генерация проекта из `project.yml` (XcodeGen) | ✅ | `project.yml` |
| Линтер, форматтер, CI-пайплайн | ✅ | `.swiftlint.yml`, `.swiftformat`, `.github/workflows/ci.yml` |
| Контракт публичного API `AniLibertyKit` | ✅ | `docs/SCAFFOLD_CONTRACT.md` |
| Модели API и декодирование (`Release`, `Episode`, `Genre`) | ✅ | `AniLibertyKit/Sources/AniLibertyKit/Models/` |
| HTTP-клиент: эндпоинты, кэш ответов, типизированные ошибки | ✅ | `AniLibertyKit/Sources/AniLibertyKit/API/` |
| Кэш постеров (`ImageCache`, actor; память и диск) | ✅ | `AniLibertyKit/Sources/AniLibertyKit/Cache/` |
| Резолвер HLS-потоков и таймкодов опенинга/эндинга | ✅ | `AniLibertyKit/Sources/AniLibertyKit/Player/` |
| «Главная»: бесконечные рейлы с общей подписью под лентой, состояния загрузки | ✅ | `App/Sources/Features/Home/` |
| Возврат ряда к первой карточке одним нажатием Menu (везде, где есть `HomeRail`) | ✅ | `App/Sources/Features/Home/HomeRail.swift` |
| «Расписание» на неделю: ленты по дням, вход из бокового меню и из ленты «Ожидается сегодня» | ✅ | `App/Sources/Features/Schedule/` |
| Карточка релиза: чипы, рейтинги AniLiberty/Shikimori/MAL, описание, жанры, панель серий за «Смотреть», блоки «Работа над релизом», «Коллекции» и «Связанные релизы» | ✅ | `App/Sources/Features/Detail/` |
| Плеер: `AVPlayerViewController`, `externalMetadata`, переключение качества | ✅ | `App/Sources/Features/Player/` |
| Плеер: предыдущая/следующая серия в транспорт-баре и автопереход (переключатель, по умолчанию включён) | ✅ | `App/Sources/Features/Player/` |
| Плеер: «Сведения» о релизе и вкладка «Работа над релизом» с лентой участников в духе Apple TV | ✅ | `App/Sources/Features/Player/` |
| Согласование частоты кадров (AFR): частота читается из потока и запрашивается у телевизора | ✅ | `App/Sources/Features/Player/`, `AniLibertyKit/Sources/AniLibertyKit/Player/` |
| «Медиатека»: «Продолжить просмотр» из локального прогресса, «Избранное» и ленты пяти коллекций | ✅ | `App/Sources/Features/Library/` |
| Синхронизация прогресса с аккаунтом: переключатель в «Настройках» (включён по умолчанию), очередь отправки и слияние истории | ✅ | `App/Sources/Support/ProgressSync/`, `AniLibertyKit/Sources/AniLibertyKit/API/AniLibertyClient+Progress.swift` |
| Память позиции просмотра и кнопка «Продолжить» на карточке | ✅ | `App/Sources/Features/Player/`, `AniLibertyKit/Sources/AniLibertyKit/Persistence/` |
| Дизайн-система: токены, стеклянные плашки, focus-стили | ✅ | `App/Sources/Design/` |
| Пропуск опенинга/эндинга по таймкодам, подсказка и «Следующая серия» после титров | ✅ | `App/Sources/Features/Player/` |
| Избранное на стороне сервера: список в профиле, добавление и снятие с карточки | ✅ | `AniLibertyKit/Sources/AniLibertyKit/API/AniLibertyClient+Account.swift`, `App/Sources/Features/Profile/` |
| Каталог: поиск, фильтры (жанр, тип, год, сортировка), страницы | ✅ | `App/Sources/Features/Catalog/`, `AniLibertyKit/Sources/AniLibertyKit/Models/Catalog*.swift` |
| Профиль: привязка телевизора по коду, аватар, избранное, выход | ✅ | `App/Sources/Features/Profile/` |
| Избранное с карточки релиза: сердечко и счётчик избранного сообщества | ✅ | `App/Sources/Features/Detail/FavoriteActionView.swift` |
| Коллекции: системное меню статусов, галочка и «Убрать из коллекций» | ✅ | `App/Sources/Features/Detail/ReleaseHeroView.swift` |
| Оценка релиза десятью звёздами с сохранением на сервере | ✅ | `App/Sources/Features/Detail/RatingStarsView.swift`, `ReleaseRatingWriter.swift` |
| Прогресс по каждой серии, полоска на карточке эпизода | ✅ | `AniLibertyKit/Sources/AniLibertyKit/Persistence/` |
| Кэш страниц каталога по запросу (5 минут, без ETag — его у сервиса нет) | ✅ | `AniLibertyKit/Sources/AniLibertyKit/Cache/CatalogCache.swift` |
| «Настройки»: автопропуск опенингов и эндингов, автопереход, AFR, синхронизация прогресса, масштаб постеров | ✅ | `App/Sources/Features/Settings/` |
| Масштаб постеров на «Главной» (100–150 %, по умолчанию 130 %) | ✅ | `App/Sources/Features/Settings/PosterScaleControl.swift`, `AniLibertyKit/Sources/AniLibertyKit/Persistence/PosterScale.swift` |
| Плеер: подсказка пропуска на 30 секунд, «Следующая серия» после титров | ✅ | `App/Sources/Features/Player/` |
| Автообновление: лента каждые 5 минут и при возврате на вкладку, избранное — при входе и каждые 3 минуты | ✅ | `App/Sources/Support/AutoRefreshPolicy.swift` |
| Иконка приложения и статичный Top Shelf | ✅ | `App/Resources/Assets.xcassets/` |
| Динамический Top Shelf: карусель свежих релизов (TV Services) | 💡 | `docs/PROJECT_MEMORY.md` |
| Локализация ru/en (String Catalogs) | ✅ | `App/Resources/Localizable.xcstrings` |
| Сборка приложения под симулятор tvOS (`generic/platform=tvOS Simulator`) | ✅ | `project.yml`, `App/` |
| UI-тесты XCUITest: 40 классов-сьютов в 50 файлах — оболочка, лента, карточка, рейтинги, коллекции, плеер, каталог, медиатека, профиль | ✅ | `App/UITests/` |
| Подпись и доставка: TestFlight (платная команда, профили на год) и локальная сборка на устройство | ✅ | `scripts/release-testflight.sh`, `docs/RELEASE.md`, `docs/INSTALL_DEVICE.md` |

Значок ✅ у модулей `AniLibertyKit` означает, что `swift test --package-path AniLibertyKit`
проходит локально (**218 тестов в 25 сьютах**, без сети — на фикстурах из `Tests/…/Fixtures`).
Строки со 🚧 — код есть, но поведение на симуляторе/устройстве в рамках этой итерации не
проверялось.

Набор UI-тестов лежит в `App/UITests/` (40 классов-сьютов в 50 файлах) и ходит в живой API
AniLiberty. Кадры для этого README снимают `ReadmeShotsUITests` и `ReadmeShellShotsUITests`, ленту
участников в плеере — `PlayerInfoUITests`, неделю — `ScheduleUITests`, для App Store —
`AppStoreShotsUITests`. В CI job `ui-tests` остаётся **advisory**: он уже проходил на
GitHub-раннере (2026-11-17, 17 тестов), но после роста набора в required его ещё не перевели и
падение теста не блокирует PR.

Известные ограничения платформы и аккаунта (влияют на дизайн, а не являются временными
проблемами) перечислены в [AGENTS.md](AGENTS.md) §2. С 2026-11-27 команда платная, поэтому
App Groups, Push и CloudKit в принципе доступны, но **не настроены**: ни один экран не должен
молча рассчитывать на такие entitlements.

## Скриншоты

Кадры сняты с работающего приложения на симуляторе tvOS 27.2 **съёмочными UI-тестами**
(`ReadmeShotsUITests`, `ReadmeShellShotsUITests`; лента участников — `PlayerInfoUITests`, неделя —
`ScheduleUITests`) на текущем билде; данные — настоящий ответ API AniLiberty. История в «Медиатеке» на
кадрах — тестовые записи прогресса, которые приложение пишет само (`-uiTestingSeedProgress`): релизы
настоящие, позиции фиксированные, чтобы полоски и подпись «Серия 3 · 63 %» были одинаковыми в каждом
прогоне. Исходники — PNG 3840×2160 из вложений съёмочных тестов, в репозитории лежат JPEG
1920×1080. Домашний экран tvOS снят вне теста — через `xcrun simctl io booted screenshot`: прогон
XCUITest ставит на домашний экран свою иконку раннера.

| «Главная»: рейлы и общая подпись под лентой | Расписание на неделю | Карточка релиза |
| --- | --- | --- |
| ![Главная](docs/screenshots/feed.jpg) | ![Расписание](docs/screenshots/schedule.jpg) | ![Карточка релиза](docs/screenshots/detail.jpg) |

| Меню коллекций | Оценка десятью звёздами | Избранное и счётчик сообщества |
| --- | --- | --- |
| ![Коллекции](docs/screenshots/detail-collections.jpg) | ![Рейтинг звёздами](docs/screenshots/detail-rating.jpg) | ![Избранное](docs/screenshots/detail-favorite.jpg) |

| «Продолжить» и полоска прогресса | Панель серий за «Смотреть» | Плеер (транспорт-бар) |
| --- | --- | --- |
| ![Продолжить и полоска](docs/screenshots/detail-progress.jpg) | ![Панель серий](docs/screenshots/episode-panel.jpg) | ![Плеер](docs/screenshots/player.jpg) |

| «Работа над релизом» в плеере | Качество в транспорт-баре | «Медиатека»: продолжение просмотра |
| --- | --- | --- |
| ![Лента участников](docs/screenshots/player-staff.jpg) | ![Выбор качества](docs/screenshots/quality.jpg) | ![Медиатека](docs/screenshots/library.jpg) |

| «Медиатека»: коллекции аккаунта | Настройки: переключатели и синхронизация | Профиль: привязка телевизора по коду |
| --- | --- | --- |
| ![Ленты коллекций](docs/screenshots/library-collections.jpg) | ![Настройки](docs/screenshots/settings.jpg) | ![Привязка телевизора](docs/screenshots/profile.jpg) |

| Каталог: сетка и фильтры | Фильтр по жанру | Домашний экран tvOS: иконка и Top Shelf при фокусе |
| --- | --- | --- |
| ![Каталог](docs/screenshots/catalog.jpg) | ![Фильтр по жанру](docs/screenshots/catalog-filter.jpg) | ![Иконка и Top Shelf](docs/screenshots/home.jpg) |

## Требования

- **macOS** с Xcode, в комплекте которого есть **tvOS SDK 27.0 или новее** (проект проверен на
  Xcode 27.2 / tvOS SDK 27.2, Swift 6.4; минимальная цель — tvOS 27.0, ADR 0029).
- **XcodeGen 2.46.0** — CI ставит ровно эту версию из GitHub release; `brew install xcodegen`
  даст более новую. Файл `AniTV.xcodeproj` не коммитится: он генерируется из `project.yml`
  (см. [ADR 0004](docs/DECISIONS.md)).
- **SwiftFormat 0.64.6** и **SwiftLint 0.65.1** — распинуты так же, из releases (не из Homebrew).
  Версии зафиксированы в комментариях конфигов: правила подобраны и проверены именно на них.
- **xcbeautify 3.2.1** — для читаемого вывода `xcodebuild`; CI берёт universal-сборку из release.
- Симулятор tvOS: в рантайме tvOS 27.2 устройства называются `Apple TV 4K (4th generation)`;
  симулятора `3rd generation` в этом рантайме нет.

## Сборка и запуск

Проект генерируется, а не редактируется руками:

```bash
xcodegen generate
```

Сборка приложения для симулятора tvOS:

```bash
xcodebuild -project AniTV.xcodeproj -scheme AniTV \
  -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' \
  -derivedDataPath .build/DerivedData build | xcbeautify
```

Для стабильности лучше указывать UDID устройства, а не имя:

```bash
xcodebuild -project AniTV.xcodeproj -scheme AniTV \
  -destination 'id=1CEE9693-F8EB-45A4-8223-1679EE0EFC5A' \
  -derivedDataPath .build/DerivedData build | xcbeautify
```

Запуск в симуляторе:

```bash
xcrun simctl boot "Apple TV 4K (4th generation)"
xcrun simctl install booted .build/DerivedData/Build/Products/Debug-appletvsimulator/AniTV.app
xcrun simctl launch --console-pty booted tv.anitv.client
```

Эта команда проверена в текущем окружении: `xcodegen generate` и
`xcodebuild ... -destination 'generic/platform=tvOS Simulator' CODE_SIGNING_ALLOWED=NO build`
завершаются успехом (BUILD SUCCEEDED). Именно её использует CI, поэтому имя симулятора не нужно.

### Установка на физический Apple TV

Для тестировщиков основной путь — **TestFlight** (см. `docs/RELEASE.md`). Локальная сборка нужна
разработчику: приставка с tvOS 27.0 или новее, Apple ID с доступом к платной команде (ADR 0033) в
*Xcode ▸ Settings ▸ Accounts* и сопряжение Mac ↔ Apple TV по сети: в Device Hub
(**Xcode ▸ Open Developer Tool ▸ Device Hub**) нажать `+` → *Pair Nearby Device…*, на приставке
держать открытым экран «Настройки ▸ Пульты и устройства ▸ Пульт и устройства». Полная
последовательность и разбор типичных сбоев — в [`docs/INSTALL_DEVICE.md`](docs/INSTALL_DEVICE.md)
(файл написан при бесплатном аккаунте; ограничение «профиль на 7 дней» больше не действует).

Team ID в репозиторий не попадает: он хранится в `Config/Local.xcconfig` (файл в `.gitignore`),
который подключается из `Config/Base.xcconfig`. Без этого файла проект генерируется и собирается
под симулятор и CI, а сборке под устройство просто не задана команда разработчика.

```bash
xcodebuild -project AniTV.xcodeproj -scheme AniTV \
  -destination 'platform=tvOS,id=UDID' -configuration Release \
  -allowProvisioningUpdates -derivedDataPath .build/DeviceDerivedData build
xcrun devicectl device install app --device UDID \
  .build/DeviceDerivedData/Build/Products/Release-appletvos/AniTV.app
```

Установка на устройство проверена 2026-11-26 (тогда — бесплатной командой, по Wi-Fi, с загрузкой
ленты; кадр — `docs/screenshots/device-feed.jpg`). Доставка через TestFlight проверена начиная с
2026-11-28: последний отгруженный на момент обновления README билд — `202612021007`; повторяется
всё командой `./scripts/release-testflight.sh`, подробности — в `docs/RELEASE.md`.

Перед отправкой изменений форматирование и линт обязательны:

```bash
swiftformat .
swiftlint --strict
```

## Тесты

Тесты живут внутри SPM-пакета и запускаются на хостовом тулчейне, без симулятора и без сети.
Проверено 2026-12-02: **218 тестов в 25 сьютах** (Swift Testing), все зелёные.

```bash
swift test --package-path AniLibertyKit
```

Фикстуры реальных ответов API лежат в `AniLibertyKit/Tests/AniLibertyKitTests/Fixtures/` и
подключаются через `Bundle.module` — в CI сеть не используется.

### UI-тесты (XCUITest)

В `App/UITests/` 40 классов-сьютов в 50 файлах: часть файлов — продолжения класса и общие драйверы
(навигация по сайдбару, меню коллекций, ожидания) и собственных тестов не содержит.

- оболочка и навигация: `NavigationShellUITests`, `NavigationSectionsUITests`,
  `NavigationStateUITests`, `SignedOutShellUITests`;
- «Главная» и рейлы: `HomeUITests`, `LatestFeedUITests`, `AutoRefreshUITests`,
  `HomeRailBackUITests`, `RailGeometryUITests`, `RailEpisodeRangeUITests`, `CardFocusEffectUITests`;
- «Расписание»: `ScheduleUITests`;
- карточка релиза: `DetailLayoutUITests`, `DetailFocusUITests`,
  `DetailHeroFocusAppearanceUITests`, `DetailSectionsUITests`, `DetailSectionSpacingUITests`,
  `DetailAccountUITests`, `DetailFavoriteUITests`, `DetailRatingStarsUITests`,
  `DetailRatingPersistenceUITests`, `DetailCollectionMenuUITests`, `DetailCollectionStateUITests`,
  `DetailEpisodePanelUITests`, `DetailResumeUITests`, `DetailAndPlayerUITests`;
- плеер: `PlayerSkipUITests`, `PlayerEpisodeNavigationUITests`, `PlayerInfoUITests`;
- «Медиатека»: `LibraryUITests`, `LibraryRefreshUITests`, `LibraryCollectionSyncUITests`,
  `LibraryFixtureIsolationUITests`;
- каталог и поиск: `CatalogUITests`;
- профиль и настройки: `ProfileUITests`, `SettingsUITests`, `SettingsLayoutUITests`;
- кадры: `AppStoreShotsUITests` (App Store), `ReadmeShotsUITests` и `ReadmeShellShotsUITests`
  (этот README), лента участников — `PlayerInfoUITests`, неделя — `ScheduleUITests`.

Сценарии двигают фокус настоящим пультом через `XCUIRemote`, ходят в **живой API AniLiberty**
(иначе экранам нечего показать) и требуют поднятого симулятора tvOS:

```bash
# UDID смотрите в `xcrun simctl list devices available`
xcodebuild test -project AniTV.xcodeproj -scheme AniTV \
  -only-testing:AniTVUITests \
  -destination 'platform=tvOS Simulator,id=1CEE9693-F8EB-45A4-8223-1679EE0EFC5A' \
  -derivedDataPath .build/DerivedData | xcbeautify
```

В CI это отдельный job `ui-tests`. Он **advisory**: падение теста не красит весь workflow и не
блокирует PR (`.xcresult` уходит артефактом, в summary появляется предупреждение). Так сделано
сознательно: сценарии зависят от живого API апстрима и от загрузки симулятора tvOS. Один зелёный
прогон на GitHub-раннере уже был (2026-11-17, 17 тестов); после роста набора job остаётся advisory,
пока не наберётся серия зелёных прогонов, и в required его ещё не перевели. Красным этот job
становится только при сбое самого раннера (не скачался инструмент, не сгенерировался проект).

## Структура репозитория

```
AGENTS.md                  рабочее соглашение для людей и AI-агентов
docs/                      память проекта, решения (ADR), заметки об API
project.yml                описание Xcode-проекта (источник истины, XcodeGen)
.github/workflows/ci.yml   сборка + тесты + формат + линт, плюс advisory UI-тесты на macOS-раннере
AniLibertyKit/             общий SPM-пакет: модели, API, кэш, плеер
  Package.swift
  Sources/AniLibertyKit/
    Models/                Codable-модели ответов API
    API/                   эндпоинты, транспорт, маппинг ошибок
    Cache/                 акторы: кэш изображений и ответов
    Player/                сборка HLS-URL, таймкоды, resume
  Tests/AniLibertyKitTests/  юнит-тесты и фикстуры
App/
  Sources/
    App/                   точка входа и sidebar-шелл (RootShellView)
    Design/                дизайн-система: токены, плашки, focus-стили
    Features/              экраны: Home, Schedule, Catalog, Detail, Player, Library, Profile, Settings
    Models/                view-модели навигации и воспроизведения
    Support/               локализация ошибок, AFR, очередь синхронизации прогресса, политики обновления
  UITests/                 XCUITest: оболочка, главная, расписание, карточка, плеер, медиатека, каталог, профиль
  Resources/               Assets.xcassets, Localizable.xcstrings
  Info.plist               генерируется XcodeGen — в git не попадает
```

Правила архитектуры: бизнес-логика — только в `AniLibertyKit`; представления тонкие и
декларативные; приложение не обращается к сетевому слою напрямую, минуя публичный API пакета.
Точный контракт публичных символов описан в `docs/SCAFFOLD_CONTRACT.md`.

## Участие в разработке

Перед первым Pull Request прочитайте [CONTRIBUTING.md](CONTRIBUTING.md) и [AGENTS.md](AGENTS.md).
Коротко: conventional commits, обязательные `swiftformat .` и `swiftlint --strict`, `swift test`
и сборка симулятора зелёные, `AniTV.xcodeproj` и `App/Info.plist` не коммитятся.

Уязвимости и утечки секретов сообщайте приватно по инструкции из [SECURITY.md](SECURITY.md).

## Лицензия

[MIT](LICENSE). Copyright (c) 2026 AniTV contributors.

Проект использует публичный API AniLiberty; права на контент, названия и логотипы сервиса
принадлежат их владельцам. AniTV не хранит и не распространяет видео — только воспроизводит то,
что возвращает API.
