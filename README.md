<div align="center">

# 🎬 anime-dlp

**CLI-утилита для скачивания аниме с плеера Kodik**

[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE.txt)
[![Python](https://img.shields.io/badge/python-3.10%2B-blue.svg)](pyproject.toml)
[![Rich](https://img.shields.io/badge/UI-rich-cyan.svg)](https://github.com/Textualize/rich)

Простой и удобный терминальный интерфейс для поиска, выбора озвучки и скачивания
аниме-сериалов и фильмов с плеера Kodik.

</div>

---

## 📖 Оглавление

- [Возможности](#-возможности)
- [Установка](#-установка)
  - [Flatpak](#flatpak)
  - [Из исходников](#из-исходников)
  - [Windows и macOS](#windows-и-macos)
  - [Сборка пакета](#сборка-пакета)
- [Использование](#-использование)
  - [Пример работы](#пример-работы)
  - [Аргументы командной строки](#аргументы-командной-строки)
- [Архитектура проекта](#-архитектура-проекта)
- [Стек технологий](#-стек-технологий)
- [Лицензия](#-лицензия)

---

## ✨ Возможности

- 🔎 **Поиск аниме** по названию (поддержка кириллицы) через [anime-parsers-ru](https://github.com/YaNesyTortiK/AnimeParsers)
- 🎙️ **Выбор озвучки** — программа показывает все доступные варианты озвучки/субтитров
- 📺 **Скачивание серии, всего сезона или фильма** одной командой
- ⚡ **Многопоточная загрузка** с докачкой по диапазонам (Range-запросы) для максимальной скорости
- 📊 **Красивый прогресс-бар** с скоростью загрузки и оставшимся временем ([rich](https://github.com/Textualize/rich))
- 🗂️ **Указание директории загрузки** через флаг `-d`
- 📝 **Логирование вывода** всей сессии в файл `anime-dlp.log` через флаг `--logging`
- 🗃️ **Разделы в GUI** — «Главное» с популярным, «Категории» по жанрам, «Избранное» и «Поиск»
- ⭐ **Избранное** — отмечайте аниме звёздочкой на его странице, отметки сохраняются между запусками
- ♻️ **Кнопка «Обновить»** — принудительно перезагружает текущий раздел и чистит весь кэш программы
- ℹ️ **О программе** — версия, ссылки и лицензия: иконка в углу окна или флаг `-a/--about` в консоли

---

## 🚀 Установка

### Flatpak

Самый простой способ — Flatpak: Python, GTK4, libadwaita и **ffmpeg** уже
входят в пакет, ставить их отдельно не нужно.

**Установка готового пакета** (если вам передали файл `anime-dlp.flatpak`):

```bash
flatpak install --user anime-dlp.flatpak
```

Запуск — через меню приложений или командой:

```bash
flatpak run io.github.alttux.AnimeDlp                       # графический интерфейс
flatpak run --command=anime-dlp io.github.alttux.AnimeDlp   # интерфейс командной строки
```

**Сборка Flatpak из исходников.** Понадобятся `flatpak` и `flatpak-builder`,
а также рантайм и SDK GNOME:

```bash
flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.gnome.Platform//49 org.gnome.Sdk//49
```

Сборка и установка:

```bash
cd packaging/flatpak
flatpak-builder --force-clean --user --install --repo=repo build-dir io.github.alttux.AnimeDlp.yml
```

Чтобы получить один файл `.flatpak` и передать его другому человеку:

```bash
flatpak build-bundle repo ../../dist/anime-dlp.flatpak io.github.alttux.AnimeDlp
```

Все шаги выше объединены в `packaging/flatpak/build.sh` — скрипт сам проверит remote и
рантайм, соберёт пакет и положит готовый `dist/anime-dlp.flatpak`:

```bash
./packaging/flatpak/build.sh
```

> Зависимости Python зафиксированы (с хешами) в `packaging/flatpak/python3-deps.json`,
> потому что во время сборки Flatpak нет доступа в сеть. Если вы поменяли
> `requirements.txt`, пересоздайте этот файл:
> ```bash
> cd packaging/flatpak
> curl -sSLO https://raw.githubusercontent.com/flatpak/flatpak-builder-tools/master/pip/flatpak-pip-generator.py
> pip install "requirements-parser>=0.11.0,<1.0.0" "packaging>=23.0"
> python flatpak-pip-generator.py --runtime='org.gnome.Sdk//49' \
>     --requirements-file=../../requirements.txt --output python3-deps \
>     --ignore-installed=Pygments
> ```
> Флаг `--runtime` заставляет резолвить пакеты внутри SDK, чтобы версии
> совпадали с Python в рантайме. `--ignore-installed=Pygments` обязателен:
> Pygments есть в самом GNOME SDK (`/usr`, только для чтения), и когда его
> версия в SDK расходится с нашей, pip пытается удалить системную копию, и
> сборка падает (`Read-only file system: '/usr/bin/pygmentize'`). С флагом
> pip ставит свою копию в `/app`, не трогая SDK.

В Flatpak файлы по умолчанию скачиваются в `~/Downloads`, а токен Kodik
хранится в `~/.var/app/io.github.alttux.AnimeDlp/data/`.

### Из исходников

Требования: **Python 3.10+**

```bash
git clone https://github.com/alttux/anime-dlp.git
cd anime-dlp

python3 -m venv .venv
source .venv/bin/activate      # для Windows: .venv\Scripts\activate

pip install -r requirements.txt
pip install .
```

После установки в окружении станет доступна команда `anime-dlp`.

Чтобы использовать графический интерфейс (флаг `--gui`), установите
дополнительную зависимость `PyGObject`, а также системные пакеты **GTK4** и
**libadwaita** (в Arch/CachyOS: `gtk4`, `libadwaita`, `python-gobject`):

```bash
pip install -r requirements.txt
pip install ".[gui]"
```

### Windows и macOS

Flatpak — только для Linux, но CLI и GUI работают и на macOS (а из исходного
кода CLI и GTK-версию GUI можно запустить и на Windows).

> **Примечание:** поддержка Qt (PyQt6) и готовых сборок (`.exe`) для Windows
> прекращена. Актуальная инструкция по запуску CLI и GTK-версии GUI на Windows
> из исходного кода (через Python / MSYS2) — в **[docs/WINDOWS.md](docs/WINDOWS.md)**.

**macOS (Homebrew)**: установить нативное macOS-приложение (Apple Silicon) и CLI можно из собственного tap [`alttux/homebrew-tap`](https://github.com/alttux/homebrew-tap):

```bash
brew tap alttux/tap
brew trust alttux/tap   # требуется в Homebrew 7+ для установки Cask

# Нативное macOS-приложение (GUI)
brew install --cask --no-quarantine alttux/tap/anime-dlp

# CLI-версия (включает ffmpeg)
brew install alttux/tap/anime-dlp-cli
```

> Если приложение установлено без флага `--no-quarantine` и macOS блокирует первый запуск, снимите атрибут карантина: `xattr -dr com.apple.quarantine /Applications/AnimeDlp.app`.

**macOS (DMG)**: готовый **`.dmg`-установщик** с нативным SwiftUI-клиентом (Liquid Glass,
AVKit-плеер; ffmpeg для HLS-серий при необходимости ставится отдельно) собирается
автоматически в CI на каждый релизный тег — скачать можно во вкладке
[Releases][releases], либо для последнего коммита в `main` — во вкладке
[Actions][actions-macos] → workflow "macOS build" → артефакты сборки. Откройте
`.dmg` и перетащите `AnimeDlp.app` в `Applications`.

[releases]: https://github.com/alttux/anime-dlp/releases
[actions-macos]: https://github.com/alttux/anime-dlp/actions/workflows/apple-build.yml

> Для серий, которые Kodik отдаёт только через HLS, нужен **ffmpeg** в
> `PATH`: на macOS — `brew install ffmpeg`, на Windows — `winget install ffmpeg`
> или скачать с [ffmpeg.org](https://ffmpeg.org/download.html). Без него
> скачаются только серии с обычной Range-раздачей.
>
> Токен Kodik и папка загрузок по умолчанию (если не указан `-d`) для
> macOS-приложения — `~/Library/Application Support/anime-dlp` и `~/Downloads`.

Собрать нативное приложение для macOS (`.app` / `.dmg`) и iOS/iPadOS (`.ipa`) из исходников можно из единой директории `apple/` скриптами в `apple/scripts/` (`open_xcode.sh`, `build_macos.sh`, `build_dmg.sh`, `build_ipa.sh` — см. [`apple/README.md`](apple/README.md)), а также через `.github/workflows/apple-build.yml`.

**Графический интерфейс (GUI)** на Linux и macOS собирается из исходников,
так как готовых pip-колёс GTK4/libadwaita для этих платформ (кроме Linux)
нет — их ставят через системный пакетный менеджер платформы.

<details>
<summary><b>GUI на macOS — через Homebrew</b></summary>

1. Поставьте [Homebrew](https://brew.sh/), затем GTK4/libadwaita/PyGObject,
   ffmpeg и GStreamer (нужен встроенному плееру для просмотра онлайн):
   ```bash
   brew install gtk4 libadwaita pygobject3 adwaita-icon-theme \
                gobject-introspection ffmpeg gstreamer
   ```
2. Создайте виртуальное окружение с доступом к системным пакетам Homebrew
   (иначе Python не увидит PyGObject, поставленный через brew) и установите
   anime-dlp в него:
   ```bash
   git clone https://github.com/alttux/anime-dlp.git
   cd anime-dlp
   "$(brew --prefix python3)/bin/python3" -m venv --system-site-packages .venv
   source .venv/bin/activate
   pip install .
   ```
3. Запуск (в активированном `.venv`):
   ```bash
   anime-dlp --gui
   ```

Готовый `.dmg` (без сборки из исходников) можно скачать во вкладке
[Releases][releases] — см. выше.
</details>

### Сборка пакета

Проект собирается стандартными средствами Python (`setuptools`):

```bash
python3 -m pip install --upgrade build
python3 -m build
```

Готовые `.whl` и `.tar.gz` появятся в директории `dist/`. Установить собранный пакет можно так:

```bash
pip install dist/anime_dlp-*.whl
```

Либо через `./packaging/build_package.sh` — он делает то же самое. Версия
увеличивается автоматически в CI (`.github/workflows/release.yml` →
`scripts/bump_version.py`), так что локальные скрипты (`packaging/build_package.sh`,
`packaging/flatpak/build.sh`) используют версию из `pyproject.toml`.

---

## 🕹 Использование

Запустите программу командой:

```bash
anime-dlp
```

По умолчанию файлы скачиваются в директорию самой программы. Чтобы указать
свою директорию для загрузки, используйте флаг `-d`:

```bash
anime-dlp -d ~/Videos/Anime
```

Далее программа проведёт вас через интерактивный диалог: поиск аниме → выбор
варианта из списка → выбор озвучки → выбор серии (или всего сезона).

### Графический интерфейс

Вместо консольного диалога можно запустить GUI (GTK4 + libadwaita):

```bash
anime-dlp --gui
```

Окно разделено на четыре раздела:

| Раздел          | Что внутри                                                                 |
|-----------------|----------------------------------------------------------------------------|
| **Главное**     | Сетка популярных аниме по рейтингу Shikimori с бесконечной прокруткой       |
| **Категории**   | Сетка жанров (Драма, Фэнтези, Сёнен, Приключения, Экшен и другие) — по клику открывается сетка аниме выбранного жанра |
| **Избранное**   | Аниме, отмеченные звёздочкой на странице аниме                              |
| **Поиск**       | Поиск по названию с подсказками по мере ввода                               |

С любой обложки открывается страница аниме: описание, жанры, рейтинг,
**звёздочка** для добавления в избранное, выбор озвучки и серий. Кнопка
**«Скачать»** в правом нижнем углу открывает системный диалог выбора папки,
после чего скачивание идёт с прогресс-барами по каждому файлу — аналогично
консольной версии.

В шапке окна две кнопки: **ⓘ** слева открывает окно «О программе» (версия,
ссылка на GitHub, лицензия, список используемых библиотек), а **⟳** справа
принудительно перезагружает текущий раздел и очищает весь кэш программы —
обложки, метаданные и сохранённый токен Kodik. Избранное при этом не
затрагивается.

<p align="center">
  <img src="docs/screenshots/screenshot_1.png" width="49%" alt="Главая" />
  <img src="docs/screenshots/screenshot_2.png" width="49%" alt="Категории" />
  <img src="docs/screenshots/screenshot_3.png" width="49%" alt="Избранное" />
  <img src="docs/screenshots/screenshot_6.png" width="49%" alt="О программе" />
</p>
<p align="center">
  <img src="docs/screenshots/screenshot_5.png" width="49%" alt="Поиск на русском" />
  <img src="docs/screenshots/screenshot_4.png" width="49%" alt="Поиск на английском" />
</p>
<p align="center">
  <img src="docs/screenshots/screenshot_7.png" width="49%" alt="Информация об аниме" />
  <img src="docs/screenshots/screenshot_8.png" width="49%" alt="Выбор озвучки" />
  <img src="docs/screenshots/screenshot_9.png" width="49%" alt="Выбор серий для скачивания" />
  <img src="docs/screenshots/screenshot_10.png" width="49%" alt="Скачивание аниме" />
</p>
<p align="center">
  <img src="docs/screenshots/screenshot_11.png" width="49%" alt="Страница после загрузки" />
</p>
<p align="center">
  
</p>

### Аргументы командной строки

| Флаг              | Описание                                                            |
|-------------------|----------------------------------------------------------------------|
| `-a`, `--about`   | Показать информацию о программе (версия, ссылки, лицензия, библиотеки) и выйти |
| `-d`, `--dir`     | Директория для скачивания аниме (по умолчанию — директория программы) |
| `--logging`       | Сохранять весь вывод консоли в файл `anime-dlp.log` внутри директории загрузки |
| `--gui`           | Запустить графический интерфейс (GTK4 + libadwaita) вместо консольного диалога |
| `-h`, `--help`    | Показать справку по аргументам                                     |

### Пример работы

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

Если выбранный тайтл — фильм, шаг с выбором серии пропускается автоматически.

Чтобы сохранить весь вывод сессии в лог-файл (например, для запуска на
домашнем сервере без интерактивного терминала под рукой):

```bash
anime-dlp -d ~/Videos/Anime --logging
# лог появится в ~/Videos/Anime/anime-dlp.log
```

---

## 🏗 Архитектура проекта

```
anime-dlp/
├── src/anime_dlp/
│   ├── main.py                # Точка входа, разбор аргументов CLI
│   ├── about.py                # Сведения о программе (для --about и окна «О программе»)
│   ├── config.py               # Конфигурационные параметры (пути, заголовки, число потоков)
│   ├── logger.py               # Логирование вывода консоли в файл (--logging)
│   ├── labels.py                # Общие текстовые метки (типы тайтлов)
│   ├── filenames.py             # Общая логика формирования имён файлов
│   ├── cli/                    # Интерфейс командной строки
│   │   ├── app.py              # Основной сценарий взаимодействия с пользователем
│   │   ├── prompts.py          # Запросы ввода у пользователя
│   │   └── display.py          # Оформление вывода (таблицы, баннеры, сообщения, --about)
│   ├── gui/                     # Графический интерфейс (--gui)
│   │   ├── __init__.py          # Точка запуска GUI (GTK4 + libadwaita)
│   │   ├── formatting.py        # Форматирование размера/скорости
│   │   ├── prefetch.py          # Фоновая предзагрузка информации об аниме
│   │   ├── refresh.py           # Очистка всех кэшей по кнопке «Обновить»
│   │   └── gtk/                 # Бэкенд на GTK4 + libadwaita
│   │       ├── app.py           # Точка входа GUI, Adw.Application
│   │       ├── window.py        # Главное окно и навигация между экранами
│   │       ├── home_page.py     # Четыре вкладки, кнопки «Обновить» и «О программе»
│   │       ├── catalog_tab.py   # Сетка обложек с бесконечной прокруткой
│   │       ├── categories_tab.py  # Сетка жанров с обложками
│   │       ├── genre_page.py    # Сетка аниме выбранного жанра
│   │       ├── favorites_tab.py # Аниме, отмеченные звёздочкой
│   │       ├── search_tab.py    # Поиск аниме с живыми подсказками
│   │       ├── cover_card.py    # Карточка обложки в сетках
│   │       ├── about_dialog.py  # Окно «О программе» (Adw.AboutDialog)
│   │       ├── details_page.py  # Выбор озвучки и серий, звёздочка, кнопка «Скачать»
│   │       └── download_page.py # Экран скачивания с прогресс-барами
│   └── core/                   # Основная бизнес-логика
│       ├── __init__.py         # Стабильный публичный API ядра (ленивые реэкспорты) для клиентов
│       ├── anime_service.py    # Поиск, каталог, жанры и получение ссылок на скачивание
│       ├── anime_info.py       # Разбор material_data (описание, жанры, рейтинг)
│       ├── cache.py            # Дисковый кэш обложек и метаданных
│       ├── jsonstore.py        # Общие примитивы JSON-хранилищ (чтение, атомарная запись)
│       ├── favorites.py        # Хранилище избранного (JSON)
│       ├── watch_history.py    # История просмотров и позиции плеера
│       ├── settings.py         # Настройки приложения + экспорт/импорт резервной копии
│       ├── translations.py     # Хранилище выбранных озвучек
│       ├── playback.py         # Источник серий для онлайн-плеера (кэш ссылок, предзагрузка, пробинг MP4 с повтором)
│       ├── downloader.py       # Многопоточное скачивание: адаптивные Range-куски, докачка (в т.ч. оборванных кусков), HLS через ffmpeg
│       ├── episodes.py         # Пакетное скачивание серий (общее для CLI и GUI)
│       ├── http.py             # Потоковые keep-alive HTTP-сессии с retry-политикой
│       └── token_manager.py    # Хранение и получение Kodik-токена
├── apple/                      # Единый нативный Apple GUI (macOS + iOS + iPadOS, SwiftUI + AVKit + PythonKit + XcodeGen) и скрипты сборки .app/.dmg/.ipa
├── packaging/                  # Конфигурации и скрипты упаковки (Flatpak, Linux desktop/icons, PyInstaller, wheel/sdist)
├── docs/                       # Документация (WINDOWS.md), скриншоты и промпты обложек жанров
├── scripts/                    # Служебные скрипты (bump_version.py)
├── tests/                      # Автотесты
├── pyproject.toml              # Метаданные и зависимости пакета
├── requirements.txt            # Зафиксированные версии зависимостей
└── LICENSE.txt                 # Лицензия MIT
```

Проект скачивает видео с плеера **Kodik**, используя библиотеку
[anime-parsers-ru](https://github.com/YaNesyTortiK/AnimeParsers) для поиска и
получения прямых ссылок, после чего запускает многопоточную загрузку с
докачкой по диапазонам байт (если сервер их поддерживает).

---

## 🛠 Стек технологий

- [anime_parsers_ru](https://pypi.org/project/anime-parsers-ru/) — поиск и получение ссылок на видео с Kodik
- [rich](https://github.com/Textualize/rich) — оформление терминального интерфейса, таблицы и прогресс-бары
- [requests](https://docs.python-requests.org/) — HTTP-запросы и скачивание файлов
- [beautifulsoup4](https://www.crummy.com/software/BeautifulSoup/) — парсинг HTML
- [PyGObject](https://pygobject.gnome.org/) + **GTK4** / **libadwaita** — графический интерфейс (опционально, `--gui`)

---

## 📄 Лицензия

Проект распространяется под лицензией [MIT](LICENSE.txt).
