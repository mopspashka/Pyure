<div align="center">

<img src="docs/banner.png" alt="Pyure" width="100%" />

# Pyure

[![Release](https://img.shields.io/github/v/release/mopspashka/Pyure?label=release)](https://github.com/mopspashka/Pyure/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/mopspashka/Pyure/ci.yml?label=CI)](https://github.com/mopspashka/Pyure/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/mopspashka/Pyure)](LICENSE)

[English](#en) · [Русский](#ru) · [Norsk](#nb)

</div>

---
<a id="en"></a>

Minimalist offline audio player for Android, Windows, and Linux. Strictly local music playback — no ads, accounts, streaming, or broad storage permissions.

### Screenshots

![Pyure main menu](docs/screenshots/albums-en.jpg)

| Album | Player |
| :---: | :---: |
| ![Pyure album](docs/screenshots/album-en.jpg) | ![Pyure player](docs/screenshots/player-en.jpg) |

![Pyure tracks](docs/screenshots/tracks-en.png)

### Platforms

- **Android 7+** (`arm64-v8a`, `armeabi-v7a`, `x86_64`) — Pixel (including GrapheneOS), Samsung, Honor, Xiaomi, and other devices.
- **Windows 10 / 11** (`x64`) — installer and Portable ZIP.
- **Linux** (`x64`) — Debian, Ubuntu, Arch Linux, Fedora.

### Supported formats

- **Standard:** `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC`
- **Lossless:** `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA`
- **Hi-Res:** `DSD (.dsf / .dff)` (duration, tags, and cover art for `.dsf`)

### Features

- **Library:** multiple music folders, fast silent auto-sync on startup, local SQLite cache, `.cue` sheet parsing (`UTF-8`, `UTF-16`, `Windows-1251`), embedded and folder artwork (`cover.jpg` / `folder.jpg`), filename fallback when tags are missing, automatic grouping of single-track albums into "Singles" while preserving per-track artist and artwork.
- **Navigation:** Albums, Tracks, and More (Folders, Playlists, Search, folder management), customizable menu (pin Folders, Playlists, or Search via More → Add), artist screen on artist name tap, fast `A–Z / А–Я` alphabet scrollbar, full-resolution artwork viewer.
- **Search & playlists:** instant local search with case-insensitive artist and title filters, local playlists with drag reordering, `.m3u` / `.m3u8` import and export.
- **Audio & controls:** True Gapless Playback, ReplayGain (`Album` / `Track` / `Off`), output device selection (`libmpv`), track format/sample rate/bitrate display in the player, sleep timer, Linux MPRIS v2 media controls, auto-pause on headphone/Bluetooth disconnect, and proper handling of wireless earbud wear sensors.
- **Languages & updates:** Russian, English, Norwegian (Bokmål); in-app updates from GitHub Releases with `SHA-256` verification.
- **Android privacy:** folder access only via Android Storage Access Framework (SAF).

### Installation

Prebuilt binaries are available on [Releases](https://github.com/mopspashka/Pyure/releases):

- **Android:** install `Pyure-<version>-android.apk` and pick your music folder.
- **Windows:** run `Pyure-<version>-windows-x64-setup.exe` or extract `Pyure-<version>-windows-x64-portable.zip` (stores data in `pyure_data` next to `pyure.exe`).
- **Linux** *(requires `libmpv` / `mpv`)*:
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<version>-linux-x64.deb`
  - Fedora *(with RPM Fusion Free)*: `sudo dnf install ./Pyure-<version>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<version>-linux-x64.pkg.tar.zst`
  - Portable `.tar.gz`: extract and run `sudo bash install.sh` (or `bash install.sh --user`).

### License

[MIT](LICENSE)

---
<a id="ru"></a>

Минималистичный офлайн-аудиоплеер для Android, Windows и Linux. Работает только с вашей локальной музыкой — без рекламы, аккаунтов, стриминга и лишних разрешений.

### Скриншоты

![Главное меню Pyure](docs/screenshots/albums-ru.jpg)

| Альбом | Плеер |
| :---: | :---: |
| ![Альбом Pyure](docs/screenshots/album-ru.jpg) | ![Плеер Pyure](docs/screenshots/player-ru.jpg) |

![Все треки Pyure](docs/screenshots/tracks-ru.png)

### Платформы

- **Android 7+** (`arm64-v8a`, `armeabi-v7a`, `x86_64`) — Pixel (включая GrapheneOS), Samsung, Honor, Xiaomi и другие устройства.
- **Windows 10 / 11** (`x64`) — установщик и Portable ZIP.
- **Linux** (`x64`) — Debian, Ubuntu, Arch Linux, Fedora.

### Поддерживаемые форматы

- **Обычные:** `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC`
- **Lossless:** `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA`
- **Hi-Res:** `DSD (.dsf / .dff)` (с чтением длительности, тегов и обложек для `.dsf`)

### Возможности

- **Библиотека:** несколько папок с музыкой, быстрый тихий автоподхват новых файлов при запуске, локальная база SQLite, разбор `.cue`-листов (`UTF-8`, `UTF-16`, `Windows-1251`), встроенные и локальные обложки (`cover.jpg` / `folder.jpg`), чтение артиста и названия из имени файла при пустых тегах, объединение одиночных треков из альбомов с 1 песней в альбом «Отдельное» с сохранением обложки и исполнителя каждого трека.
- **Навигация:** Альбомы, Треки и «Ещё» (Папки, Плейлисты, Поиск, управление папками), настройка меню (закрепление Папок, Плейлистов или Поиска через «Ещё → Добавить»), переход к исполнителю по нажатию на имя, быстрый алфавитный скролл `A–Z / А–Я`, полноэкранный просмотр обложек в оригинальном качестве.
- **Поиск и плейлисты:** мгновенный поиск по своей библиотеке (по исполнителю и названию, без учёта регистра и `ё/е`), локальные плейлисты с перетаскиванием треков, импорт и экспорт `.m3u` / `.m3u8`.
- **Звук и управление:** True Gapless Playback, ReplayGain (`По альбому` / `По треку` / `Выкл`), выбор устройства аудиовывода (`libmpv`), отображение формата, частоты и битрейта трека в плеере, таймер сна, MPRIS v2 на Linux, автопауза при отключении наушников и корректная работа с датчиками снятия беспроводных наушников.
- **Языки и обновления:** Русский, English, Norsk (Bokmål); встроенная проверка обновлений с GitHub Releases и сверкой `SHA-256`.
- **Приватность на Android:** доступ только к выбранным папкам через системный Storage Access Framework (SAF).

### Установка

Готовые сборки лежат в [Releases](https://github.com/mopspashka/Pyure/releases):

- **Android:** установите `Pyure-<версия>-android.apk` и выберите папку с музыкой.
- **Windows:** установщик `Pyure-<версия>-windows-x64-setup.exe` или портативный архив `Pyure-<версия>-windows-x64-portable.zip` (данные хранятся в папке `pyure_data` рядом с `pyure.exe`).
- **Linux** *(требуется `libmpv` / `mpv`)*:
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<версия>-linux-x64.deb`
  - Fedora *(с RPM Fusion Free)*: `sudo dnf install ./Pyure-<версия>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<версия>-linux-x64.pkg.tar.zst`
  - Архив `.tar.gz`: распакуйте и запустите `sudo bash install.sh` (или `bash install.sh --user`).

### Лицензия

[MIT](LICENSE)

---
<a id="nb"></a>

Minimalistisk, lokal musikkspiller for Android, Windows og Linux. Kun lokal avspilling — uten reklame, kontoer, strømming eller unødvendige tillatelser.

### Skjermbilder

![Pyure hovedmeny](docs/screenshots/albums-nb.jpg)

| Album | Spiller |
| :---: | :---: |
| ![Pyure album](docs/screenshots/album-nb.jpg) | ![Pyure spiller](docs/screenshots/player-nb.jpg) |

![Pyure spor](docs/screenshots/tracks-nb.png)

### Plattformer

- **Android 7+** (`arm64-v8a`, `armeabi-v7a`, `x86_64`) — Pixel (inkludert GrapheneOS), Samsung, Honor, Xiaomi og andre enheter.
- **Windows 10 / 11** (`x64`) — installasjonsprogram og Portable ZIP.
- **Linux** (`x64`) — Debian, Ubuntu, Arch Linux, Fedora.

### Støttede formater

- **Vanlige:** `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC`
- **Lossless:** `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA`
- **Hi-Res:** `DSD (.dsf / .dff)` (varighet, tagger og omslag for `.dsf`)

### Funksjoner

- **Bibliotek:** flere musikkmapper, rask stille autosynkronisering ved oppstart, lokal SQLite-database, `.cue`-ark (`UTF-8`, `UTF-16`, `Windows-1251`), innebygde og lokale omslag (`cover.jpg` / `folder.jpg`), lesing fra filnavn når tagger mangler, automatisk samling av ettsporsalbum i «Enkeltspor» med egen artist og omslag for hvert spor.
- **Navigasjon:** Album, Spor og Mer (Mapper, Spillelister, Søk, mappeinnstillinger), tilpassbar meny (fest Mapper, Spillelister eller Søk via Mer → Legg til), artistvisning ved trykk på artistnavn, rask alfabetisk rulling `A–Z / А–Я`, fullskjermsvisning av omslag i original kvalitet.
- **Søk og spillelister:** raskt lokalt søk med artist- og tittelfilter, lokale spillelister med dra-og-slipp-sortering samt import og eksport av `.m3u` / `.m3u8`.
- **Lyd og styring:** True Gapless Playback, ReplayGain (`Album` / `Spor` / `Av`), valg av lydenhet (`libmpv`), visning av lydformat, samplingsfrekvens og bitrate i spilleren, søvntimer, Linux MPRIS v2-mediekontroller, automatisk pause ved frakobling av hodetelefoner/Bluetooth og riktig håndtering av børesensorer på trådløse ørepropper.
- **Språk og oppdateringer:** Russisk, Engelsk, Norsk (Bokmål); innebygde oppdateringer fra GitHub Releases med `SHA-256`-kontroll.
- **Personvern på Android:** kun tilgang til valgte mapper via Storage Access Framework (SAF).

### Installasjon

Ferdige bygg ligger på [Releases](https://github.com/mopspashka/Pyure/releases):

- **Android:** installer `Pyure-<versjon>-android.apk` og velg musikkmappe.
- **Windows:** kjør `Pyure-<versjon>-windows-x64-setup.exe` eller pakk ut `Pyure-<versjon>-windows-x64-portable.zip` (lagrer data i `pyure_data` ved siden av `pyure.exe`).
- **Linux** *(krever `libmpv` / `mpv`)*:
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<versjon>-linux-x64.deb`
  - Fedora *(med RPM Fusion Free)*: `sudo dnf install ./Pyure-<versjon>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<versjon>-linux-x64.pkg.tar.zst`
  - Portabel `.tar.gz`: pakk ut og kjør `sudo bash install.sh` (eller `bash install.sh --user`).

### Lisens

[MIT](LICENSE)
