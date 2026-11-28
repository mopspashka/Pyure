# Pyure

[![Release](https://img.shields.io/github/v/release/rcorsar/Pyure?label=release)](https://github.com/rcorsar/Pyure/releases)
[![CI](https://github.com/rcorsar/Pyure/actions/workflows/ci.yml/badge.svg)](https://github.com/rcorsar/Pyure/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/rcorsar/Pyure)](LICENSE)

[Русский](#русский) · [English](#english)

---

## Русский

Локальный офлайн MP3-плеер без рекламы, аккаунтов и лишних разрешений.
Работает исключительно с вашей папкой с музыкой на устройстве.

### Скриншоты

![Сетка альбомов Pyure](docs/screenshots/albums.jpg)

| Экран альбома | Экран воспроизведения |
| :---: | :---: |
| ![Экран альбома Pyure](docs/screenshots/album.jpg) | ![Экран плеера Pyure](docs/screenshots/player.jpg) |

### Поддерживаемые платформы

- **Android (Android 7+)** — **Google Pixel (включая GrapheneOS)**, **Samsung (One UI)**, **Honor (MagicOS)**, **Xiaomi / Redmi (HyperOS / MIUI)** и другие Android-смартфоны (`arm64-v8a`, `armeabi-v7a`, `x86_64`).
- **Windows** — **Windows 10** и **Windows 11** (`x64`, необходимые системные библиотеки VC++ включены в установщик).
- **Linux (`x64`)** — **Debian**, **Ubuntu**, **Arch Linux** и **Fedora**.

### Что умеет

- Сканирует выбранную папку и подпапки с MP3, сохраняет библиотеку в локальный кэш SQLite.
- Читает ID3-теги и обложки (встроенные в файл или `cover.jpg` / `folder.jpg` рядом). Если теги пустые, берёт исполнителя и название из имени файла (`Исполнитель - Трек`), а альбом — из имени папки.
- Сортирует альбомы по исполнителю и названию (сначала латиница A–Z, затем кириллица А–Я) и треки по названию, альбому или дате добавления.
- Мгновенно ищет по трекам, исполнителям и альбомам, помнит последний трек, позицию и громкость.
- Надёжно играет в фоне на Android и управляется со шторки уведомлений, экрана блокировки, гарнитуры и аппаратных клавиш / SMTC на Windows.
- На Android открывает музыку через системный Storage Access Framework (SAF) и не запрашивает доступ ко всей памяти устройства; сеть используется только для встроенной проверки и скачивания обновлений с GitHub Releases.
- Поддерживает обновление прямо внутри приложения на Android (APK), Windows (установщик с автоперезапуском) и подбор пакета на Linux.

### Установка

Готовые сборки лежат на странице [Releases](https://github.com/rcorsar/Pyure/releases):

#### Android (Google Pixel (включая GrapheneOS), Samsung, Honor, Xiaomi, Redmi)
Скачайте `Pyure-<версия>-android.apk`, установите APK и при первом запуске выберите папку с музыкой (например `Music`).
Также обновления можно получать прямо внутри приложения или отслеживать репозиторий `https://github.com/rcorsar/Pyure` через **Obtainium**.

#### Windows 10 и Windows 11 (x64)
Скачайте `Pyure-<версия>-windows-x64-setup.exe` и запустите установщик.

#### Linux (`x64`)
Для системного вывода звука требуется установленный `libmpv` / `mpv` (и портал/диалог выбора папки):

- **Debian / Ubuntu**:
  ```bash
  sudo apt update && sudo apt install ./Pyure-<версия>-linux-x64.deb
  ```
- **Fedora** *(предварительно подключите RPM Fusion Free для пакета `mpv`/`mpv-libs`)*:
  ```bash
  sudo dnf install ./Pyure-<версия>-linux-x64.rpm
  ```
- **Arch Linux**:
  ```bash
  sudo pacman -U ./Pyure-<версия>-linux-x64.pkg.tar.zst
  ```
- **Портативный архив (любой из перечисленных дистрибутивов)**:
  Распакуйте `Pyure-<версия>-linux-x64.tar.gz` и запустите:
  ```bash
  sudo bash install.sh
  ```
  *(или `bash install.sh --user` для установки в `~/.local` без `sudo`)*.

### Лицензия

Проект распространяется под лицензией [MIT](LICENSE).

---

## English

Local offline MP3 player with no ads, accounts, or unnecessary permissions.
Works exclusively with your chosen music folder on the device.

### Screenshots

![Pyure albums grid](docs/screenshots/albums.jpg)

| Album view | Now Playing view |
| :---: | :---: |
| ![Pyure album view](docs/screenshots/album.jpg) | ![Pyure player view](docs/screenshots/player.jpg) |

### Supported platforms

- **Android (Android 7+)** — **Google Pixel (including GrapheneOS)**, **Samsung (One UI)**, **Honor (MagicOS)**, **Xiaomi / Redmi (HyperOS / MIUI)**, and other Android devices (`arm64-v8a`, `armeabi-v7a`, `x86_64`).
- **Windows** — **Windows 10** and **Windows 11** (`x64`, required VC++ runtime libraries are bundled in the installer).
- **Linux (`x64`)** — **Debian**, **Ubuntu**, **Arch Linux**, and **Fedora**.

### Features

- Scans your selected folder and subfolders for MP3 files and caches the library in local SQLite storage.
- Reads ID3 tags and album art (embedded or adjacent `cover.jpg` / `folder.jpg`). Falls back to parsing filenames (`Artist - Track`) and parent folder names for albums when tags are missing.
- Sorts albums by artist and title (`A–Z` before Cyrillic `А–Я`), and tracks by title, album, or date added.
- Instant search across tracks, artists, and albums; remembers last played track, position, and volume.
- Reliable background playback on Android with notification shade, lock screen, and headset controls; hardware media keys and SMTC support on Windows.
- On Android, accesses music strictly through the system Storage Access Framework (SAF) with no broad storage permission; network access is used only for checking and downloading app updates from GitHub Releases.
- Built-in in-app updates on Android (APK) and Windows (silent setup with automatic relaunch), plus distro-matched package download on Linux.

### Installation

Prebuilt binaries are available on the [Releases](https://github.com/rcorsar/Pyure/releases) page:

#### Android (Google Pixel (including GrapheneOS), Samsung, Honor, Xiaomi, Redmi)
Download `Pyure-<version>-android.apk`, install the APK, and pick your music folder (such as `Music`) on first launch.
Updates are also supported directly inside the app or via **Obtainium** tracking `https://github.com/rcorsar/Pyure`.

#### Windows 10 and Windows 11 (x64)
Download `Pyure-<version>-windows-x64-setup.exe` and run the installer.

#### Linux (`x64`)
Requires system `libmpv` / `mpv` for audio output (and a desktop portal / folder picker dialog):

- **Debian / Ubuntu**:
  ```bash
  sudo apt update && sudo apt install ./Pyure-<version>-linux-x64.deb
  ```
- **Fedora** *(enable RPM Fusion Free first for `mpv`/`mpv-libs`)*:
  ```bash
  sudo dnf install ./Pyure-<version>-linux-x64.rpm
  ```
- **Arch Linux**:
  ```bash
  sudo pacman -U ./Pyure-<version>-linux-x64.pkg.tar.zst
  ```
- **Portable archive (any of the distros above)**:
  Extract `Pyure-<version>-linux-x64.tar.gz` and run:
  ```bash
  sudo bash install.sh
  ```
  *(or `bash install.sh --user` to install into `~/.local` without `sudo`)*.

### License

Licensed under the [MIT License](LICENSE).
