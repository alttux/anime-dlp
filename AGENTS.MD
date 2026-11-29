# Суть проекта
Проект предназначен для скачивания аниме (например, на домашнем сервере) через
CLI **или** GTK4/libadwaita GUI при помощи библиотеки
[anime-parsers-ru](https://github.com/YaNesyTortiK/AnimeParsers), используя
плеер Kodik. Пакет называется `anime-dlp`, устанавливается как консольная
команда `anime-dlp`, распространяется как обычный Python-пакет и как Flatpak
(`io.github.alttux.AnimeDlp`).

# Принцип работы (CLI)
1. Пользователь запускает программу через терминал, указывая при необходимости
   директорию загрузки и флаг логирования:
```
anime-dlp -d <ДИРЕКТОРИЯ КУДА СКАЧАЕТСЯ АНИМЕ> [--logging]
```
Если директория не указана — файлы скачаются в `downloads/` рядом с
программой (вне Flatpak и вне PyInstaller-сборки) либо в `~/Downloads`
(внутри Flatpak или в собранном PyInstaller-исполняемом файле для
Windows/macOS — см. `config.py`, `IS_FROZEN`).
Флаг `--logging` дублирует весь вывод консоли в файл `anime-dlp.log` внутри
директории загрузки.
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
7. Скачивание идёт многопоточно с докачкой по HTTP Range-запросам и
   прогресс-баром (rich). Если сервер Kodik отдаёт только HLS-прокси-ссылку
   (без поддержки Range), скачивание автоматически переключается на HLS через
   `ffmpeg`.

## Пример работы
```bash
$ anime-dlp -d ~/Videos/Anime

Введите название аниме: Рандеву с жизнью
Поиск...

Найдено аниме:
  1. Рандеву с жизнью: приговор Маюми (2015) [shikimori: 24655]
  2. Рандеву с жизнью OVA-1 (2013) [shikimori: 17641]
  3. Рандеву с жизнью [ТВ-1] (2013) [shikimori: 15583]
  4. Рандеву с жизнью [ТВ-2] (2014) [shikimori: 19163]
  5. Рандеву с жизнью [ТВ-3] (2019) [shikimori: 36633]

Выберите номер аниме: 3

# программа показывает панель с описанием, жанрами, статусом, рейтингом и тд.

Получение информации об озвучках...

Доступные озвучки (всего серий: 12):
  1. [Озвучка] AniDUB (12 эп.)
  2. [Озвучка] AniLibria.TV (12 эп.)
  3. [Озвучка] SHIZA Project (12 эп.)
  4. [Озвучка] Studio Band (12 эп.)
  5. [Озвучка] ODALETYDUB (3 эп.)

Выберите номер озвучки: 2

Доступны серии с 1 по 12
Введите номер серии (или 'all' для скачивания всех): all

# далее программа показывает прогресс скачивания в виде прогресс-бара
```

# Графический интерфейс (GUI)
Вместо консольного диалога программу можно запустить с флагом `--gui` —
откроется окно на GTK4 + libadwaita, повторяющее тот же сценарий: поиск с
живыми подсказками → карточка с информацией об аниме, выбором озвучки и
серий → системный диалог выбора папки загрузки → прогресс-бары по каждому
файлу → экран «Готово» с кнопками «Открыть» и «Показать в папке».
GUI — опциональная зависимость (`PyGObject`, устанавливается через
`pip install ".[gui]"`), поэтому импортируется лениво (только при `--gui`),
чтобы CLI не требовал GTK.

Бизнес-логика (поиск, получение ссылок, скачивание с колбэком прогресса)
переиспользуется между CLI и GUI через `core/` — сама GUI ничего не знает
про сеть/парсинг напрямую.

# Архитектура проекта
```
anime-dlp/
├── src/anime_dlp/
│   ├── main.py                  # Точка входа, разбор аргументов CLI (-d, --logging, --gui)
│   ├── config.py                 # Пути (в т.ч. Flatpak-режим), заголовки запросов, число потоков
│   ├── logger.py                 # Логирование вывода консоли в файл (--logging)
│   ├── labels.py                  # Текстовые метки (типы тайтлов, статусы)
│   ├── filenames.py               # Формирование безопасных имён файлов
│   ├── cli/                      # Интерфейс командной строки
│   │   ├── app.py                # Основной сценарий взаимодействия с пользователем
│   │   ├── prompts.py            # Запросы ввода у пользователя
│   │   └── display.py            # Оформление вывода (таблицы, панели, баннеры, сообщения)
│   ├── gui/                       # Графический интерфейс (GTK4 + libadwaita, --gui)
│   │   ├── app.py                 # Точка входа GUI, Adw.Application
│   │   ├── window.py              # Главное окно и навигация между экранами
│   │   ├── search_page.py         # Поиск аниме с живыми подсказками
│   │   ├── details_page.py        # Информация об аниме, выбор озвучки и серий, кнопка «Скачать»
│   │   ├── download_page.py       # Экран скачивания с прогресс-барами, кнопки «Открыть»/«Показать в папке»
│   │   └── formatting.py          # Форматирование размера/скорости для GUI
│   └── core/                     # Основная бизнес-логика (используется и CLI, и GUI)
│       ├── __init__.py           # Стабильный публичный API ядра (ленивые реэкспорты) для клиентов
│       ├── anime_service.py      # Поиск аниме и получение ссылок на скачивание
│       ├── anime_info.py         # Извлечение описания/жанров/рейтинга/статуса из material_data
│       ├── cache.py              # Дисковый кэш обложек и метаданных
│       ├── jsonstore.py          # Общие примитивы JSON-хранилищ (favorites/settings/translations/watch_history)
│       ├── favorites.py          # Избранное (JSON под DATA_DIR)
│       ├── watch_history.py      # История просмотров и позиции плеера
│       ├── settings.py           # Настройки + экспорт/импорт резервной копии
│       ├── translations.py       # Выбранные озвучки
│       ├── playback.py           # Источник серий для онлайн-плеера (кэш ссылок, предзагрузка, пробинг MP4)
│       ├── downloader.py         # Многопоточное скачивание с колбэком прогресса, докачка, HLS-фолбэк через ffmpeg
│       ├── episodes.py           # Пакетное скачивание серий (общее для CLI и GUI)
│       ├── http.py               # Потоковые keep-alive HTTP-сессии с retry-политикой
│       └── token_manager.py      # Хранение и получение Kodik-токена
├── data/                          # Desktop-файл, AppStream-метаданные и иконка для Flatpak
├── flatpak/                       # Манифест и скрипт сборки Flatpak-пакета
│   ├── io.github.alttux.AnimeDlp.yml
│   └── build.sh                   # Сборка + бамп версии, кладёт anime-dlp.flatpak в корень
├── packaging/
│   ├── pyinstaller_entry.py       # Точка входа для ручной PyInstaller-сборки CLI (любая платформа)
│   ├── macos_gui_entry.py         # Точка входа GUI для macOS .app-бандла (PyInstaller, --windowed)
│   └── macos/
│       ├── make_icns.sh           # SVG-иконка проекта → AnimeDlp.icns (rsvg-convert + iconutil)
│       └── build.sh               # Сборка dist/AnimeDlp.app через PyInstaller (GTK4/libadwaita из Homebrew)
├── scripts/
│   └── bump_version.py            # Увеличивает patch-версию в pyproject.toml и metainfo.xml на 1
├── screenshots/                   # Скриншоты GUI для README
├── .github/workflows/
│   ├── flatpak.yml                # CI: сборка Flatpak (Linux)
│   ├── windows-build.yml          # CI: сборка Windows CLI .exe (PyInstaller, без GUI)
│   ├── macos-build.yml            # CI: сборка macOS Apple Silicon .app + .dmg (GUI, Homebrew + PyInstaller)
│   └── macos-universal-build.yml  # CI: универсальная сборка macOS universal2 (arm64 + x86_64, PyQt6 + delocate-merge)
├── build.sh                       # Сборка Python-пакета (wheel/sdist) + бамп версии
├── pyproject.toml                 # Метаданные и зависимости пакета
├── requirements.txt                # Зафиксированные версии зависимостей
├── WINDOWS.md                      # Подробная пошаговая инструкция: CLI+GUI на Windows из исходников
└── LICENSE.txt                     # Лицензия MIT
```

Проект скачивает видео с плеера **Kodik**, используя библиотеку
[anime-parsers-ru](https://github.com/YaNesyTortiK/AnimeParsers) для поиска и
получения прямых ссылок (включая `material_data` с Shikimori/Kinopoisk/IMDB
для карточки с информацией об аниме), после чего запускает многопоточную
загрузку с докачкой по диапазонам байт, либо, если сервер не отдаёт видео
через Range-запросы, скачивание через HLS-поток при помощи `ffmpeg`.

# Сборка и версионирование
- Python-пакет: `./build.sh` (или вручную `python3 -m build`) — собирает
  wheel/sdist в `dist/`.
- Flatpak: `./flatpak/build.sh` — добавляет remote flathub, ставит
  рантайм/SDK при отсутствии, собирает и упаковывает `anime-dlp.flatpak` в
  корень проекта.
- Оба скрипта перед сборкой вызывают `scripts/bump_version.py`, который
  увеличивает patch-версию в `pyproject.toml` на 1 и синхронизирует её с
  последним `<release>` в `data/io.github.alttux.AnimeDlp.metainfo.xml` —
  версия общая для wheel/sdist и Flatpak-пакета и растёт при каждой сборке
  любого из них.
- macOS (GitHub Actions):
  - Apple Silicon (`.github/workflows/macos-build.yml`, `runs-on: macos-15`, `aarch64`): ставит GTK4/libadwaita/PyGObject/GStreamer через Homebrew, генерирует иконку (`packaging/macos/make_icns.sh`), собирает `dist/AnimeDlp.app` через PyInstaller (`packaging/macos/build.sh` + `packaging/macos_gui_entry.py`), упаковывает в `.dmg` через `create-dmg` и прикрепляет к GitHub Release.
  - Universal (`.github/workflows/macos-universal-build.yml`, `runs-on: macos-latest`, `universal2`): собирает толстый universal2-бинарник (arm64 + x86_64) на базе официального Python 3.12 universal2 с мержем нативных срезов через `delocate-merge`, собирает `dist/AnimeDlp.app` с валидацией через `lipo -archs` и упаковывает в `AnimeDlp-macOS-<версия>-universal.dmg`.
- Windows (GitHub Actions, `.github/workflows/windows-build.yml`): собирает
  автономный CLI-исполняемый файл (`.exe`, без GUI) через PyInstaller
  (`packaging/pyinstaller_entry.py`) и прикрепляет его к GitHub Release при
  пуше тега `v*.*.*`. GUI под Windows автоматически не собирается (готовых
  pip-колёс GTK4/libadwaita нет) — запускается из исходников вручную через
  MSYS2, подробная инструкция в `WINDOWS.md`.
- Flatpak — только для Linux (сборка через `flatpak.yml`). Готовых
  GTK4-пакетов для Windows/macOS в pip нет — их устанавливают через
  системный пакетный менеджер платформы (см. README → «Windows и macOS»).

Подробная инструкция по установке и использованию — в `README.md`.
