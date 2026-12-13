# Anime DLP — Нативный Apple-клиент (macOS, iOS, iPadOS)

Единое мультиплатформенное приложение для **macOS 26+**, **iOS 26+** и **iPadOS 26+** на базе **SwiftUI (Liquid Glass)**, **AVKit**, **MediaPlayer (Now Playing / Control Center)**, **Apple Handoff** и встроенного **Python 3.14** ([BeeWare `Python-Apple-support`](https://github.com/beeware/Python-Apple-support) + [`PythonKit`](https://github.com/pvieito/PythonKit)), переиспользующее общее ядро `anime_dlp.core`.

## Требования

- Xcode 26+ (с macOS SDK и iOS SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- Python 3.14 (или `.venv` в корне репозитория с `pip install .`)

## Быстрый старт в Xcode

Одна команда скачает/распакует `Python.xcframework` (iOS + macOS), соберёт pure-Python `site-packages`, сгенерирует `apple/AnimeDlp.xcodeproj` из [`project.yml`](project.yml) и откроет проект в Xcode:

```bash
./apple/scripts/open_xcode.sh
```

В Xcode доступен **единый мультиплатформенный таргет `AnimeDlp`**: выберите в списке устройств **My Mac**, **iPad**, **iPhone** или симулятор и нажмите Run (`⌘R`).

> Для работы **Apple Handoff** между Mac и iPad/iPhone оба устройства должны быть подписаны одним и тем же Apple Developer Team ID (подойдёт бесплатный Personal Team в Xcode) и входить в один Apple ID (iCloud).

## Сборка дистрибутивов из командной строки

Все скрипты сохраняют готовые артефакты в `dist/` и **не изменяют** версию в `pyproject.toml`:

- **macOS `.app`** (Release + `--self-test`):
  ```bash
  ./apple/scripts/build_macos.sh
  # Для подписи вашим Team ID (нужно для Handoff):
  DEVELOPMENT_TEAM=<YOUR_TEAM_ID> ./apple/scripts/build_macos.sh
  ```
- **macOS `.dmg`**:
  ```bash
  ./apple/scripts/build_dmg.sh dist/AnimeDlp.app AnimeDlp dist/AnimeDlp.dmg
  ```
- **iOS / iPadOS unsigned `.ipa`** (для AltStore / SideStore / Sideloadly / TrollStore):
  ```bash
  ./apple/scripts/build_ipa.sh
  ```

## Структура `apple/`

- `project.yml` — декларативная конфигурация единого Xcode-проекта (XcodeGen).
- `Assets.xcassets/` — полноразмерная 3D-иконка приложения (Светлая, Тёмная, Тонированная) и иконка для экрана «О программе».
- `Sources/AnimeDlp/` — общий SwiftUI-код, `Bridge/PythonBridge.swift`, `Resources/apple_bridge.py`, `Platform/` (`PlatformShim`, `HandoffManager`), `Player/` (`PlayerSession`, `NativeAVPlayerView`, `NowPlayingManager`).
- `scripts/` — подготовка встроенного Python-рантайма и сборка `.app` / `.dmg` / `.ipa`.
