<div align="center">

<img src="docs/banner.png" alt="Pyure" width="100%" />

# Pyure

[![Release](https://img.shields.io/github/v/release/mopspashka/Pyure?label=release)](https://github.com/mopspashka/Pyure/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/mopspashka/Pyure/ci.yml?label=CI)](https://github.com/mopspashka/Pyure/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/mopspashka/Pyure)](LICENSE)

[Русский](#ru) · [English](#en) · [Norsk](#nb)

</div>

---
<a id="ru"></a>

Локальный офлайн-плеер для Android, Windows и Linux. Без рекламы, аккаунтов и лишних разрешений. Поддерживает популярные и lossless/Hi-Res форматы, CUE-листы и поиск открытой музыки онлайн.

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

### Форматы

- **Стандартные:** `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC`
- **Lossless:** `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA`
- **Hi-Res:** `DSD (.dsf / .dff)` (с чтением длительности, тегов и обложек для `.dsf`)

### Возможности

- **Библиотека:** несколько корневых папок, локальная база SQLite, разбор `.cue`-листов (`UTF-8`, `UTF-16`, `Windows-1251`), чтение тегов и обложек (`cover.jpg` / `folder.jpg` или встроенные), разбор имён файлов при пустых тегах.
- **Навигация:** Альбомы, Треки и раздел «Ещё» (Папки, Плейлисты, Онлайн, Поиск, управление папками), экран исполнителя по клику на имя артиста, быстрый алфавитный скролл `A–Z / А–Я`, полноэкранный просмотр обложек.
- **Плейлисты:** локальные списки с перетаскиванием треков, импорт и экспорт `.m3u` / `.m3u8`.
- **Звук:** True Gapless Playback, ReplayGain (`По альбому` / `По треку` / `Выкл`), выбор устройства вывода (`libmpv`), таймер сна, автопауза при отключении наушников и Bluetooth.
- **Поиск и онлайн:** мгновенный офлайн-поиск с фильтрами по исполнителю и названию + поиск по 10 открытым каталогам (Archive.org, Audius, Openverse, ccMixter, Funkwhale, HearThis.at, Wikimedia, Radio Browser, SomaFM, iTunes 30с) с сохранением треков во вкладку «Онлайн».
- **Языки и обновления:** Русский, English, Norsk (Bokmål); встроенные обновления из GitHub Releases с проверкой `SHA-256`.
- **Приватность на Android:** доступ к музыке только через системный Storage Access Framework (SAF) без доступа ко всей памяти.

### Установка

Сборки лежат на странице [Releases](https://github.com/mopspashka/Pyure/releases):

- **Android:** скачайте `Pyure-<версия>-android.apk`, установите и добавьте папку с музыкой.
- **Windows:** установщик `Pyure-<версия>-windows-x64-setup.exe` или портативный архив `Pyure-<версия>-windows-x64-portable.zip` (настройки и база хранятся в `pyure_data` рядом с `pyure.exe`).
- **Linux** *(требуется `libmpv` / `mpv`)*:
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<версия>-linux-x64.deb`
  - Fedora *(с RPM Fusion Free)*: `sudo dnf install ./Pyure-<версия>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<версия>-linux-x64.pkg.tar.zst`
  - Архив `.tar.gz`: распакуйте и выполните `sudo bash install.sh` (или `bash install.sh --user`).

### Лицензия

[MIT](LICENSE)

---
<a id="en"></a>

Local offline audio player for Android, Windows, and Linux. No ads, accounts, or broad storage permissions. Supports common and lossless/Hi-Res formats, CUE sheets, and optional online search across open music catalogs.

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

### Formats

- **Standard:** `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC`
- **Lossless:** `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA`
- **Hi-Res:** `DSD (.dsf / .dff)` (duration, embedded tags, and cover art for `.dsf`)

### Features

- **Library:** multiple root folders, local SQLite cache, `.cue` sheet parsing (`UTF-8`, `UTF-16`, `Windows-1251`), embedded and folder artwork (`cover.jpg` / `folder.jpg`), filename fallback when tags are missing.
- **Navigation:** Albums, Tracks, and More (Folders, Playlists, Online, Search, folder management), artist screen on artist name tap, fast `A–Z / А–Я` alphabet scrollbar, full-resolution artwork viewer.
- **Playlists:** local playlists with drag reordering and `.m3u` / `.m3u8` import & export.
- **Audio:** True Gapless Playback, ReplayGain (`Album` / `Track` / `Off`), output device selection (`libmpv`), sleep timer, auto-pause when headphones or Bluetooth disconnect.
- **Search & online:** instant offline search with artist/title filters plus search across 10 public catalogs (Archive.org, Audius, Openverse, ccMixter, Funkwhale, HearThis.at, Wikimedia, Radio Browser, SomaFM, iTunes 30s) with an Online saved list.
- **Languages & updates:** Russian, English, Norwegian (Bokmål); in-app updates from GitHub Releases with `SHA-256` verification.
- **Android privacy:** uses system Storage Access Framework (SAF) only, with no broad storage permission.

### Installation

Prebuilt binaries are on [Releases](https://github.com/mopspashka/Pyure/releases):

- **Android:** download `Pyure-<version>-android.apk`, install, and add your music folder.
- **Windows:** run `Pyure-<version>-windows-x64-setup.exe` or extract `Pyure-<version>-windows-x64-portable.zip` (keeps data in `pyure_data` next to `pyure.exe`).
- **Linux** *(requires `libmpv` / `mpv`)*:
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<version>-linux-x64.deb`
  - Fedora *(with RPM Fusion Free)*: `sudo dnf install ./Pyure-<version>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<version>-linux-x64.pkg.tar.zst`
  - Portable `.tar.gz`: extract and run `sudo bash install.sh` (or `bash install.sh --user`).

### License

[MIT](LICENSE)

---
<a id="nb"></a>

Lokal, frakoblet musikkspiller for Android, Windows og Linux. Uten reklame, kontoer eller unødvendige tillatelser. Støtter vanlige og lossless/Hi-Res-formater, CUE-ark og søk i åpne musikkataloger på nett.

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

### Formater

- **Vanlige:** `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC`
- **Lossless:** `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA`
- **Hi-Res:** `DSD (.dsf / .dff)` (varighet, tagger og omslag for `.dsf`)

### Funksjoner

- **Bibliotek:** flere rotmapper, lokal SQLite-database, `.cue`-ark (`UTF-8`, `UTF-16`, `Windows-1251`), innebygde og lokale omslag (`cover.jpg` / `folder.jpg`), lesing fra filnavn når tagger mangler.
- **Navigasjon:** Album, Spor og Mer (Mapper, Spillelister, På nett, Søk, mappeinnstillinger), artistvisning ved trykk på artistnavn, rask alfabetisk rulling `A–Z / А–Я`, fullskjermsvisning av omslag.
- **Spillelister:** lokale lister med dra-og-slipp-sortering samt import og eksport av `.m3u` / `.m3u8`.
- **Lyd:** True Gapless Playback, ReplayGain (`Album` / `Spor` / `Av`), valg av lydenhet (`libmpv`), søvntimer, automatisk pause når hodetelefoner eller Bluetooth kobles fra.
- **Søk og nett:** raskt lokalt søk med artist-/tittelfilter pluss søk i 10 åpne kataloger (Archive.org, Audius, Openverse, ccMixter, Funkwhale, HearThis.at, Wikimedia, Radio Browser, SomaFM, iTunes 30s) med lagring i «På nett».
- **Språk og oppdateringer:** Russisk, Engelsk, Norsk (Bokmål); innebygde oppdateringer fra GitHub Releases med `SHA-256`-kontroll.
- **Personvern på Android:** bruker kun systemets Storage Access Framework (SAF), uten bred lagringstilgang.

### Installasjon

Ferdige bygg ligger på [Releases](https://github.com/mopspashka/Pyure/releases):

- **Android:** last ned `Pyure-<versjon>-android.apk`, installer og legg til musikkmappe.
- **Windows:** kjør `Pyure-<versjon>-windows-x64-setup.exe` eller pakk ut `Pyure-<versjon>-windows-x64-portable.zip` (lagrer data i `pyure_data` ved siden av `pyure.exe`).
- **Linux** *(krever `libmpv` / `mpv`)*:
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<versjon>-linux-x64.deb`
  - Fedora *(med RPM Fusion Free)*: `sudo dnf install ./Pyure-<versjon>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<versjon>-linux-x64.pkg.tar.zst`
  - Portabel `.tar.gz`: pakk ut og kjør `sudo bash install.sh` (eller `bash install.sh --user`).

### Lisens

[MIT](LICENSE)
