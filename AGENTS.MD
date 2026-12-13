# Суть проекта
Проект предназначен для скачивания и просмотра аниме (в том числе на домашнем
сервере) через CLI, GTK4/libadwaita GUI (`--gui`) **или** нативный macOS GUI
(SwiftUI + Liquid Glass + AVKit) при помощи библиотеки
[anime-parsers-ru](https://github.com/YaNesyTortiK/AnimeParsers), используя
плеер Kodik. Пакет называется `anime-dlp`, устанавливается как консольная
команда `anime-dlp`, распространяется как обычный Python-пакет, как Flatpak
(`io.github.alttux.AnimeDlp`) и как автономный macOS `.app` / `.dmg`.

# Принцип работы (CLI)
1. Пользователь запускает программу через терминал, указывая при необходимости
   директорию загрузки и флаг логирования:
```
anime-dlp -d <ДИРЕКТОРИЯ КУДА СКАЧАЕТСЯ АНИМЕ> [--logging]
anime-dlp --about
anime-dlp --version
```
Если директория не указана — файлы скачиваются в `~/Downloads`, а данные
приложения (токен `.kodik_token`, `favorites.json`, `settings.json`,
`translations.json`) сохраняются в пользовательскую директорию данных ОС
(`DATA_DIR` через `_user_data_dir()` в `config.py`, внутри Flatpak —
`XDG_DATA_HOME`), не засоряя дерево исходников. Кэш (`CACHE_DIR`, включая
`watched.json`) хранится в пользовательской cache-директории ОС.
Флаг `--logging` дублирует весь вывод консоли в файл `anime-dlp.log` внутри
директории загрузки. Флаг `-a/--about` печатает сведения о программе
(версия, автор, лицензия, ссылки, список библиотек — всё из `about.py`) и
завершает работу до создания директорий и любых сетевых действий.
2. После запуска программа попросит название аниме (поддерживается кириллица).
3. Программа найдёт варианты и выведет пронумерованный список (с годом, типом
   и `shikimori_id`), чтобы пользователь выбрал нужный.
4. Сразу после выбора программа показывает карточку с информацией об аниме —
   статус, эпизоды, рейтинг Shikimori, жанры, студия, описание и ссылка на
   постер (данные берутся из `material_data`, который Kodik уже отдаёт вместе
   с результатами поиска — без дополнительных запросов).
5. Программа ищет варианты озвучки выбранного аниме и выводит пронумерованный
   список со всеми доступными озвучками, чтобы пользователь выбрал нужную.
6. Программа спрашивает, какую серию нужно скачать, или скачать весь сезон
   (принимает на вход либо номер серии, либо `all`; если это фильм — шаг
   пропускается).
7. Скачивание идёт многопоточно (очередь кусков по 8 МБ на `NUM_THREADS`
   потоков, повтор каждого куска с места обрыва) по HTTP Range-запросам и
   с прогресс-баром (rich). Данные пишутся в `<файл>.part`, готовые куски
   отмечаются в `<файл>.part.json`: после Ctrl+C/обрыва повторный запуск
   докачивает только недостающее, а готовый файл появляется под своим именем
   только целиком. Уже скачанный файл того же размера пропускается. Ссылка на
   следующую серию запрашивается в фоне, пока качается текущая
   (`core/episodes.py` — общий сценарий для CLI и GUI). Если сервер Kodik
   отдаёт только HLS-прокси-ссылку (без поддержки Range), скачивание
   автоматически переключается на HLS через `ffmpeg`.

# Графический интерфейс (GUI)
Вместо консольного диалога на Linux/Windows программу можно запустить с флагом
`--gui` (GTK4 + libadwaita), а на Apple-платформах (macOS, iOS, iPadOS) — через
единый нативный SwiftUI-клиент (`apple/`, интегрируется с `anime_dlp.core` через
`PythonKit`, встроенный `Python.xcframework` и `apple_bridge.py`).

Главная страница разбита на четыре вкладки (`home_page.py` / `MainWindowView.swift`):
1. **Главное** (`catalog_tab.py`) — сетка популярных аниме по рейтингу
   Shikimori с бесконечной прокруткой.
2. **Категории** (`categories_tab.py`) — сетка из 19 жанров
   (`anime_service.GENRES` = `Api.AnimeGenres.get_list()`). Обложка карточки
   жанра — статичная картинка (промпты — в `docs/genre-posters-prompts/`);
   `gui/genre_posters.get_genre_poster(genre)` отдаёт её байты из
   `gui/assets/genre_posters/*.jpg`, входящих в пакет через
   `[tool.setuptools.package-data]` в `pyproject.toml`. Клик открывает
   `genre_page.py` — тот же `CatalogTab` с `get_genre_anime`.
3. **Избранное** (`favorites_tab.py`) — хранится списком полных записей Kodik в
   `DATA_DIR/favorites.json` (`core/favorites.py`).
4. **Поиск** (`search_tab.py`) — поиск по названию с живыми подсказками.

Дополнительные возможности GUI:
- История просмотра (`core/watch_history.py`) в `CACHE_DIR/watched.json` (не
  удаляется при очистке кэша `cache.clear_all()`). Серия считается
  просмотренной с 90% длительности или по концу; позиция сохраняется каждые
  5 с и при выходе.
- Настройки и резервное копирование (`core/settings.py`): тема, палитра, папка
  загрузки, экспорт/импорт настроек, избранного, истории и токена в JSON.
- Онлайн-плеер: на Linux/Windows через GStreamer (`gtk/player_page.py`), на
  macOS — нативный `AVKit` (`PlayerPageView.swift` + Picture-in-Picture).
- Бизнес-логика переиспользуется между CLI, GTK4 GUI и macOS SwiftUI GUI через
  `core/` (`core/__init__.py` предоставляет стабильный публичный API ядра).

# Архитектура проекта
```
anime-dlp/
├── src/anime_dlp/
│   ├── __init__.py                # anime_dlp.__version__ (importlib.metadata)
│   ├── main.py                    # Точка входа CLI (-d, --logging, --gui, -a, --version)
│   ├── about.py                   # Сведения о программе: версия, ссылки, лицензия, библиотеки
│   ├── config.py                  # Пути (DATA_DIR, CACHE_DIR, DOWNLOAD_DIR), заголовки, число потоков
│   ├── logger.py                  # Логирование вывода консоли в файл (--logging)
│   ├── labels.py                  # Текстовые метки (типы тайтлов, статусы)
│   ├── filenames.py               # Формирование безопасных имён файлов
│   ├── cli/                       # Интерфейс командной строки
│   │   ├── app.py                 # Основной сценарий взаимодействия с пользователем
│   │   ├── prompts.py             # Запросы ввода у пользователя
│   │   └── display.py             # Оформление вывода (таблицы, панели, баннеры, --about)
│   ├── gui/                       # Графический интерфейс (--gui) и общие хелперы GUI
│   │   ├── __init__.py            # Точка входа run_gui (GTK4 + libadwaita)
│   │   ├── formatting.py          # Форматирование размера/скорости, итог скачивания
│   │   ├── desktop.py             # «Показать в папке» средствами ОС
│   │   ├── prefetch.py            # Фоновая предзагрузка озвучек/серий
│   │   ├── refresh.py             # Очистка кэшей и токена по кнопке «Обновить»
│   │   ├── genre_posters.py       # Статичные AI-обложки жанров (см. assets/)
│   │   ├── assets/                # Иконки и 19 JPG-обложек жанров (package-data)
│   │   └── gtk/                   # Бэкенд GTK4 + libadwaita
│   │       ├── app.py             # Adw.Application, глобальный CSS
│   │       ├── window.py          # Главное окно, Adw.NavigationView, тосты
│   │       ├── home_page.py       # Четыре вкладки + кнопки в шапке
│   │       ├── catalog_tab.py     # Сетка обложек с бесконечной прокруткой
│   │       ├── categories_tab.py  # Сетка жанров с обложками
│   │       ├── genre_page.py      # Сетка аниме выбранного жанра
│   │       ├── favorites_tab.py   # Аниме, отмеченные звёздочкой
│   │       ├── search_tab.py      # Поиск аниме с живыми подсказками
│   │       ├── cover_card.py      # Карточка обложки в сетках
│   │       ├── about_dialog.py    # Окно «О программе»
│   │       ├── settings_dialog.py # Окно настроек и резервного копирования
│   │       ├── theme_manager.py   # Темы и палитры GTK
│   │       ├── details_page.py    # Информация, звёздочка, озвучка, серии, «Скачать»
│   │       ├── related_card.py    # Карточки связанных аниме
│   │       ├── player_page.py     # Онлайн-плеер (GStreamer playbin → gtk4paintablesink)
│   │       └── download_page.py   # Экран скачивания с прогресс-барами
│   └── core/                      # Основная бизнес-логика (CLI, GTK4, macOS)
│       ├── __init__.py            # Стабильный публичный API ядра (ленивые реэкспорты)
│       ├── anime_service.py       # Поиск, каталог, жанры и ссылки на скачивание
│       ├── anime_info.py          # Разбор material_data
│       ├── cache.py               # Дисковый кэш обложек и метаданных под CACHE_DIR
│       ├── jsonstore.py           # Общие примитивы JSON-хранилищ
│       ├── favorites.py           # Избранное под DATA_DIR
│       ├── watch_history.py       # Просмотренные серии и позиции: CACHE_DIR/watched.json
│       ├── settings.py            # Настройки приложения + экспорт/импорт резервной копии
│       ├── translations.py        # Выбранные озвучки: DATA_DIR/translations.json
│       ├── playback.py            # Источник серий для плеера
│       ├── downloader.py          # Многопоточное Range-скачивание, докачка, HLS через ffmpeg
│       ├── episodes.py            # Пакетное скачивание серий
│       ├── http.py                # Потоковые keep-alive HTTP-сессии с retry-политикой
│       └── token_manager.py       # Хранение, получение и удаление Kodik-токена
├── apple/                         # Единый нативный Apple GUI (macOS/iOS/iPadOS 26+, SwiftUI + Liquid Glass + AVKit + Handoff)
│   ├── project.yml                # Единый multiplatform XcodeGen-конфиг (PythonKit + Python.xcframework)
│   ├── Info.plist                 # Генерируемый Info.plist (NSUserActivityTypes, UIFileSharingEnabled, UIBackgroundModes)
│   ├── README.md                  # Документация и команды сборки Apple-клиента
│   ├── Assets.xcassets/           # 3D Light/Dark/Tinted AppIcon + AboutAppIcon
│   ├── Sources/AnimeDlp/          # Исходники SwiftUI-приложения и Resources/apple_bridge.py
│   └── scripts/                   # Подготовка Python.xcframework и сборка .app/.dmg/.ipa
│       ├── open_xcode.sh          # Подготовка рантайма + xcodegen + открытие AnimeDlp.xcodeproj
│       ├── prepare_python_runtime.sh  # BeeWare Python 3.14 XCFramework + pure-Python site-packages
│       ├── xcode_install_python.sh    # Xcode Build Phase (iOS .fwork / macOS site-packages)
│       ├── build_macos.sh         # Сборка автономного Release dist/AnimeDlp.app + --self-test
│       ├── build_dmg.sh           # Создание .dmg-установщика через hdiutil
│       └── build_ipa.sh           # Сборка Release unsigned dist/AnimeDlp.ipa
├── packaging/                     # Конфигурации и скрипты упаковки дистрибутивов
│   ├── build_package.sh           # Сборка Python-пакета (wheel/sdist) в dist/
│   ├── flatpak/                   # Манифест, зависимости и сборка Flatpak
│   │   ├── io.github.alttux.AnimeDlp.yml
│   │   ├── python3-deps.json
│   │   └── build.sh               # Кладет anime-dlp.flatpak в dist/
│   ├── linux/                     # Desktop-файл, AppStream-метаданные и SVG-иконка
│   │   ├── io.github.alttux.AnimeDlp.desktop
│   │   ├── io.github.alttux.AnimeDlp.metainfo.xml
│   │   └── icons/io.github.alttux.AnimeDlp.svg
│   └── pyinstaller/
│       └── pyinstaller_entry.py   # Точка входа для ручной PyInstaller-сборки CLI
├── docs/                          # Документация и вспомогательные материалы
│   ├── WINDOWS.md                 # Инструкция: CLI и GTK-GUI на Windows из исходников
│   ├── screenshots/               # Скриншоты GUI для README
│   └── genre-posters-prompts/     # Промпты NanoBanana для AI-обложек жанров
├── scripts/
│   └── bump_version.py            # Увеличивает patch-версию в pyproject.toml и metainfo.xml
├── tests/                         # Юнит-тесты (python -m unittest discover -s tests)
├── .github/workflows/
│   ├── release.yml                # CI: авто-бамп версии, тег, GitHub Release, вызов сборок
│   ├── flatpak.yml                # CI: сборка Flatpak (Linux)
│   └── apple-build.yml            # CI: сборка единого Apple-проекта (macOS .dmg + iOS/iPadOS .ipa, arm64)
├── pyproject.toml                 # Метаданные и зависимости пакета
├── requirements.txt               # Зафиксированные версии зависимостей
├── README.md                      # Основная документация
├── AGENTS.md                      # Инструкции и архитектура проекта (CLAUDE.md — симлинк)
└── LICENSE.txt                    # Лицензия MIT
```

# Сборка и версионирование
- Единый источник версии — поле `version` в `pyproject.toml`. Она читается
  во время выполнения через `anime_dlp.__version__` (`importlib.metadata`).
- Версия увеличивается **автоматически и только в CI**: `.github/workflows/release.yml`
  при каждом пуше в `main` (игнорируя `*.md` и `docs/**`) вызывает
  `scripts/bump_version.py`, который обновляет `pyproject.toml` и
  `packaging/linux/io.github.alttux.AnimeDlp.metainfo.xml`, коммитит изменение
  от имени `github-actions[bot]`, создаёт тег `v<версия>`, GitHub Release и
  запускает `apple-build.yml` и `flatpak.yml`.
- Локальные скрипты сборки (`./packaging/build_package.sh`,
  `./packaging/flatpak/build.sh`, `./apple/scripts/build_macos.sh`,
  `./apple/scripts/build_ipa.sh`) версию **не трогают** и сохраняют все
  артефакты в `dist/`.
- Apple (`.github/workflows/apple-build.yml`, `runs-on: macos-26`, `arm64`):
  ставит `python@3.14`, `xcodegen`, `create-dmg` через Homebrew, создаёт `.venv`
  с `pip install .`, прогоняет unit-тесты, собирает из единого `apple/project.yml`
  автономный `dist/AnimeDlp.app` (`apple/scripts/build_macos.sh` + `--self-test`),
  упаковывает `.dmg` через `create-dmg`, собирает unsigned `.ipa`
  (`apple/scripts/build_ipa.sh`) и прикрепляет оба артефакта с `.sha256` к GitHub Release.
- Flatpak — только для Linux (`.github/workflows/flatpak.yml` и
  `./packaging/flatpak/build.sh`).
