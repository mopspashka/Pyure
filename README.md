<div align="center">

<img src="docs/icon.png" alt="Pyure" width="112" height="112" />

# Pyure

[![Release](https://img.shields.io/github/v/release/mopspashka/Pyure?label=release)](https://github.com/mopspashka/Pyure/releases)
[![CI](https://github.com/mopspashka/Pyure/actions/workflows/ci.yml/badge.svg)](https://github.com/mopspashka/Pyure/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/mopspashka/Pyure)](LICENSE)

[English](#en) · [Русский](#ru) · [Norsk](#nb)

</div>

---
<a id="en"></a>
A primarily local offline audio player with no ads, accounts, or intrusive permissions — supporting popular & hardware DAP audio formats alongside optional online search for free, open-licensed music.

### Screenshots

![Pyure main menu](docs/screenshots/albums-en.jpg)

| Album view | Now Playing view |
| :---: | :---: |
| ![Pyure album view](docs/screenshots/album-en.jpg) | ![Pyure track view](docs/screenshots/player-en.jpg) |

| All tracks | Online tracks |
| :---: | :---: |
| ![Pyure all tracks](docs/screenshots/tracks-en.png) | ![Pyure online tracks](docs/screenshots/online.png) |

| Online search | Offline search |
| :---: | :---: |
| ![Pyure online search](docs/screenshots/search-online.jpg) | ![Pyure offline search](docs/screenshots/search-offline.jpg) |

### Supported platforms

- **Android (Android 7+)** — **Google Pixel (including GrapheneOS)**, **Samsung (One UI)**, **Honor (MagicOS)**, **Xiaomi / Redmi (HyperOS / MIUI)**, and other Android devices (`arm64-v8a`, `armeabi-v7a`, `x86_64`).
- **Windows** — **Windows 10** and **Windows 11** (`x64`, installer with bundled VC++ runtime libraries, plus standalone **Portable ZIP**).
- **Linux (`x64`)** — **Debian**, **Ubuntu**, **Arch Linux**, and **Fedora**.

### Supported audio formats & codecs

- **Lossy & standard**: `MP3`, `AAC`, `M4A`, `M4B`, `OGG (Vorbis)`, `Opus`, `WMA`, `Musepack (.mpc)`
- **Lossless & uncompressed**: `FLAC`, `ALAC`, `WAV`, `AIFF (.aif/.aiff/.aifc)`, `Monkey's Audio (.ape)`, `WavPack (.wv)`, `True Audio (.tta)`, `MKA`/`WebA`
- **Hi-Res / hardware DAP formats**: `DSD (.dsf / .dff)` (including `.dsf` duration and embedded ID3/artwork reading)

### Features

- Scans your selected music folders and subfolders (multiple root folders supported), parses **`.cue` sheets** (`UTF-8`, `UTF-16`, `Windows-1251`) to split single-file images into virtual tracks, and caches your library in SQLite.
- Reads tags and album art (`ID3`, `Vorbis`, `MP4`, `FLAC`, `RIFF`, `APEv2`, `DSF`, or adjacent `cover.jpg` / `folder.jpg`). Falls back to parsing filenames (`Artist - Track`) and parent folder names for albums when tags are missing.
- **Folders** tab for hierarchical directory browsing (on Android SAF and desktop), plus sorting albums by artist/title (`A–Z` before Cyrillic `А–Я`) and tracks by title, album, or date added.
- **Playlists + M3U/M3U8**: local SQLite playlists with drag reordering, album/folder quick-add, and `.m3u`/`.m3u8` import & export.
- **True Gapless Playback**, **ReplayGain** (`Album` / `Track` / `Off`), **audio output device selection** (`libmpv` WASAPI/Pulse/PipeWire), and a **Sleep Timer** (`10–90 min` or end of current track).
- Split **Offline / Online** search in the **Search** tab with dedicated **By artist** and **By title** filters (case-insensitive across lowercase, uppercase, accented letters, and album artist/title): instant filtering across local SQLite plus search across 10 public catalogs (**Archive.org**, **Audius**, **Openverse / Creative Commons**, **ccMixter**, **Funkwhale**, **HearThis.at**, **Wikimedia Commons**, live **Radio Browser** streams, **SomaFM**, and official 30s **iTunes** previews).
- Dedicated **Online** tab where you can save favorite tracks found online, stream them with artwork, and remove them anytime.
- Reliable background playback on Android with notification shade, lock screen, and headset controls; hardware media keys and SMTC support on Windows.
- On Android, accesses local music strictly through the system Storage Access Framework (SAF) with no broad storage permission; network access is used only for open online music search/streaming and GitHub Releases updates.
- **Interface languages**: instant switching between **Russian**, **English**, and **Norwegian (Bokmål)** with system locale auto-detection.
- Built-in in-app updates with **SHA-256 checksum verification** (`SHA256SUMS.txt`) on Android (APK), Windows (silent setup or **Portable** ZIP via `portable` marker / `pyure_data`), and Linux.

### Installation

Prebuilt binaries are available on the [Releases](https://github.com/mopspashka/Pyure/releases) page:

#### Android (Google Pixel (including GrapheneOS), Samsung, Honor, Xiaomi, Redmi)
- **GitHub Releases**: Download `Pyure-<version>-android.apk`, install the APK, and pick your music folder (such as `Music`) on first launch. Updates are supported directly inside the app with SHA-256 verification.

#### Windows 10 and Windows 11 (x64)
- **Installer**: Download `Pyure-<version>-windows-x64-setup.exe` and run the setup.
- **Portable**: Download `Pyure-<version>-windows-x64-portable.zip` and extract anywhere — includes the `portable` marker file so settings, database, and cache stay in `pyure_data` next to `pyure.exe`.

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

---
<a id="ru"></a>
Преимущественно локальный офлайн-плеер без рекламы, аккаунтов и лишних разрешений — с поддержкой множества аудиоформатов (включая форматы аппаратных Hi-Fi плееров) и встроенным поиском бесплатной открытой музыки онлайн.

### Скриншоты

![Главное меню Pyure](docs/screenshots/albums-ru.jpg)

| Экран альбома | Экран трека |
| :---: | :---: |
| ![Окно альбома Pyure](docs/screenshots/album-ru.jpg) | ![Окно трека Pyure](docs/screenshots/player-ru.jpg) |

| Все треки | Онлайн-треки |
| :---: | :---: |
| ![Все треки Pyure](docs/screenshots/tracks-ru.png) | ![Онлайн-треки Pyure](docs/screenshots/online.png) |

| Поиск по онлайн-трекам | Поиск по оффлайн-трекам |
| :---: | :---: |
| ![Поиск по онлайн-трекам Pyure](docs/screenshots/search-online.jpg) | ![Поиск по оффлайн-трекам Pyure](docs/screenshots/search-offline.jpg) |

### Поддерживаемые платформы

- **Android (Android 7+)** — **Google Pixel (включая GrapheneOS)**, **Samsung (One UI)**, **Honor (MagicOS)**, **Xiaomi / Redmi (HyperOS / MIUI)** и другие Android-смартфоны (`arm64-v8a`, `armeabi-v7a`, `x86_64`).
- **Windows** — **Windows 10** и **Windows 11** (`x64`, установщик с необходимыми библиотеками VC++, а также автономная **Portable ZIP**-версия).
- **Linux (`x64`)** — **Debian**, **Ubuntu**, **Arch Linux** и **Fedora**.

### Поддерживаемые аудиоформаты и кодеки

- **Популярные и с потерями**: `MP3`, `AAC`, `M4A`, `M4B`, `OGG (Vorbis)`, `Opus`, `WMA`, `Musepack (.mpc)`
- **Lossless и нежатые**: `FLAC`, `ALAC`, `WAV`, `AIFF (.aif/.aiff/.aifc)`, `Monkey's Audio (.ape)`, `WavPack (.wv)`, `True Audio (.tta)`, `MKA`/`WebA`
- **Hi-Res / физические плееры (DAP)**: `DSD (.dsf / .dff)` (с чтением длительности и встроенных ID3/обложек для `.dsf`)

### Что умеет

- Сканирует выбранные папки с музыкой и подпапки (поддерживается сразу несколько корневых папок), разбирает **`.cue`-листы** (`UTF-8`, `UTF-16`, `Windows-1251`) для разбивки цельных альбомов-образов на виртуальные треки и сохраняет локальную библиотеку в SQLite.
- Читает метаданные и обложки (встроенные ID3/Vorbis/MP4/FLAC/RIFF/APEv2/DSF или `cover.jpg` / `folder.jpg` рядом). Если теги пустые, берёт исполнителя и название из имени файла (`Исполнитель - Трек`), а альбом — из имени папки.
- **Вкладка «Папки»** для древовидной навигации по реальным папкам и подпапкам коллекции (через Android SAF и на ПК), плюс сортировка альбомов по исполнителю и названию (сначала латиница A–Z, затем кириллица А–Я) и треков по названию, альбому или дате добавления.
- **Локальные плейлисты + M3U/M3U8**: хранение в SQLite с изменением порядка перетаскиванием, быстрым добавлением треков, альбомов и папок, а также импортом и экспортом `.m3u` / `.m3u8`.
- **True Gapless Playback**, **ReplayGain** (`По альбому` / `По треку` / `Выкл`), **выбор устройства аудиовывода** (`libmpv` WASAPI / PulseAudio / PipeWire / AudioTrack) и **таймер сна** (`10–90 мин` или остановка после текущего трека).
- Раздельный поиск (**Оффлайн** и **Онлайн**) во вкладке **«Поиск»** с двумя фильтрами **«По исполнителю»** и **«По названию»** (поиск по исполнителю и названию альбома или трека без разницы между строчными/заглавными буквами и `ё`/`е`): мгновенный локальный поиск и поиск по 10 открытым площадкам (**Archive.org**, **Audius**, **Openverse / Creative Commons**, **ccMixter**, **Funkwhale**, **HearThis.at**, **Wikimedia Commons**, **Radio Browser**, **SomaFM** и 30-секундные превью **iTunes**).
- Отдельная вкладка **«Онлайн»**, куда можно добавлять понравившиеся треки из онлайн-поиска, слушать их потоково с обложками и при необходимости удалять.
- Надёжно играет в фоне на Android и управляется со шторки уведомлений, экрана блокировки, гарнитуры и аппаратных клавиш / SMTC на Windows.
- На Android открывает локальную музыку через системный Storage Access Framework (SAF) и не запрашивает доступ ко всей памяти устройства; сеть используется только для онлайн-поиска/стриминга открытой музыки и проверки обновлений с GitHub Releases.
- **Переключение языка интерфейса**: мгновенная смена языка (**Русский**, **English**, **Norsk Bokmål**) с автоопределением по системе.
- Поддерживает обновление прямо внутри приложения с проверкой **SHA-256** (`SHA256SUMS.txt`) на Android (APK), Windows (тихий установщик или **Portable** ZIP с маркером `portable` и локальной папкой `pyure_data`) и подбор пакета на Linux.

### Установка

Готовые сборки лежат на странице [Releases](https://github.com/mopspashka/Pyure/releases):

#### Android (Google Pixel (включая GrapheneOS), Samsung, Honor, Xiaomi, Redmi)
- **GitHub Releases**: скачайте `Pyure-<версия>-android.apk`, установите APK и при первом запуске выберите папку с музыкой (например `Music`). Обновления можно получать прямо внутри приложения с проверкой SHA-256.

#### Windows 10 и Windows 11 (x64)
- **Установщик**: скачайте `Pyure-<версия>-windows-x64-setup.exe` и запустите установку.
- **Portable-версия**: скачайте `Pyure-<версия>-windows-x64-portable.zip` и распакуйте в любую папку (файл-маркер `portable` уже внутри, все настройки и БД хранятся в локальной папке `pyure_data`).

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
<a id="nb"></a>
En hovedsakelig lokal, frakoblet musikkspiller uten reklame, kontoer eller unødvendige tillatelser — med støtte for vanlige og Hi-Fi/DAP-lydformater, samt valgfritt nettsøk etter gratis, åpent lisensiert musikk.

### Skjermbilder

![Pyure hovedmeny](docs/screenshots/albums-nb.jpg)

| Albumvisning | Spiller nå |
| :---: | :---: |
| ![Pyure albumvisning](docs/screenshots/album-nb.jpg) | ![Pyure sporvisning](docs/screenshots/player-nb.jpg) |

| Alle spor | Nettspor |
| :---: | :---: |
| ![Pyure alle spor](docs/screenshots/tracks-nb.png) | ![Pyure nettspor](docs/screenshots/online.png) |

| Nettsøk | Frakoblet søk |
| :---: | :---: |
| ![Pyure nettsøk](docs/screenshots/search-online.jpg) | ![Pyure frakoblet søk](docs/screenshots/search-offline.jpg) |

### Støttede plattformer

- **Android (Android 7+)** — **Google Pixel (inkludert GrapheneOS)**, **Samsung (One UI)**, **Honor (MagicOS)**, **Xiaomi / Redmi (HyperOS / MIUI)** og andre Android-enheter (`arm64-v8a`, `armeabi-v7a`, `x86_64`).
- **Windows** — **Windows 10** og **Windows 11** (`x64`, installasjonsprogram med inkluderte VC++-biblioteker, samt frittstående **Portable ZIP**).
- **Linux (`x64`)** — **Debian**, **Ubuntu**, **Arch Linux** og **Fedora**.

### Støttede lydformater og kodeker

- **Vanlige og komprimerte**: `MP3`, `AAC`, `M4A`, `M4B`, `OGG (Vorbis)`, `Opus`, `WMA`, `Musepack (.mpc)`
- **Lossless og ukomprimerte**: `FLAC`, `ALAC`, `WAV`, `AIFF (.aif/.aiff/.aifc)`, `Monkey's Audio (.ape)`, `WavPack (.wv)`, `True Audio (.tta)`, `MKA`/`WebA`
- **Hi-Res / maskinvare-DAP-formater**: `DSD (.dsf / .dff)` (inkludert lesing av varighet og innebygde ID3-tagger/omslag for `.dsf`)

### Funksjoner

- Skanner valgte musikkmapper og undermapper (støtter flere rotmapper samtidig), tolker **`.cue`-ark** (`UTF-8`, `UTF-16`, `Windows-1251`) for å dele enkeltfil-album i virtuelle spor, og lagrer biblioteket lokalt i SQLite.
- Leser tagger og albumomslag (`ID3`, `Vorbis`, `MP4`, `FLAC`, `RIFF`, `APEv2`, `DSF`, eller `cover.jpg` / `folder.jpg` i samme mappe). Hvis tagger mangler, brukes filnavnet (`Artist - Spor`) og mappenavnet som album.
- **Mapper-fanen** for hierarkisk navigering i mappestrukturen (via Android SAF og på PC), samt sortering av album etter artist/tittel (`A–Z` før kyrillisk `А–Я`) og spor etter tittel, album eller dato lagt til.
- **Spillelister + M3U/M3U8**: lokale SQLite-spillelister med dra-og-slipp-sortering, rask tillegging av spor/album/mapper, samt import og eksport av `.m3u` / `.m3u8`.
- **True Gapless Playback**, **ReplayGain** (`Album` / `Spor` / `Av`), **valg av lydenhet for utgang** (`libmpv` WASAPI / PulseAudio / PipeWire / AudioTrack) og **søvntimer** (`10–90 min` eller stopp etter gjeldende spor).
- Delt **Frakoblet / På nett**-søk i **Søk**-fanen med filtrene **Etter artist** og **Etter tittel** (uavhengig av store/små bokstaver og diakritiske tegn): lynraskt lokalt søk pluss søk i 10 åpne kataloger (**Archive.org**, **Audius**, **Openverse / Creative Commons**, **ccMixter**, **Funkwhale**, **HearThis.at**, **Wikimedia Commons**, direkte **Radio Browser**-strømmer, **SomaFM** og 30-sekunders forhåndsvisninger fra **iTunes**).
- Egen **På nett**-fane der du kan lagre favorittspor fra nettsøk, strømme dem med omslag og fjerne dem når som helst.
- Pålitelig bakgrunnsavspilling på Android med varslingskontroller, låseskjerm og hodetelefonknapper; maskinvaremedietaster og SMTC-støtte på Windows.
- På Android brukes utelukkende systemets Storage Access Framework (SAF) uten brede lagringstillatelser; nettverk brukes kun til åpent nettsøk/strømming og oppdateringer fra GitHub Releases.
- **Språkvalg i grensesnittet**: umiddelbar veksling mellom **Russisk**, **Engelsk** og **Norsk (Bokmål)** med automatisk gjenkjenning av systemspråk.
- Innebygde oppdateringer med **SHA-256-kontroll** (`SHA256SUMS.txt`) på Android (APK), Windows (stille installasjon eller **Portable** ZIP med `portable`-markør / `pyure_data`) og Linux.

### Installasjon

Ferdige bygg finnes på [Releases](https://github.com/mopspashka/Pyure/releases)-siden:

#### Android (Google Pixel (inkludert GrapheneOS), Samsung, Honor, Xiaomi, Redmi)
- **GitHub Releases**: Last ned `Pyure-<versjon>-android.apk`, installer APK-en og velg musikkmappe (for eksempel `Music`) ved første oppstart. Oppdateringer støttes direkte i appen med SHA-256-verifisering.

#### Windows 10 og Windows 11 (x64)
- **Installasjonsprogram**: Last ned `Pyure-<versjon>-windows-x64-setup.exe` og kjør installasjonen.
- **Portable**: Last ned `Pyure-<versjon>-windows-x64-portable.zip` og pakk ut hvor som helst — inkluderer `portable`-markørfilen slik at innstillinger, database og hurtigbuffer lagres i `pyure_data` ved siden av `pyure.exe`.

#### Linux (`x64`)
Krever systemets `libmpv` / `mpv` for lydutgang (og en skrivebordsportal / mappevelger):

- **Debian / Ubuntu**:
  ```bash
  sudo apt update && sudo apt install ./Pyure-<versjon>-linux-x64.deb
  ```
- **Fedora** *(aktiver RPM Fusion Free først for `mpv`/`mpv-libs`)*:
  ```bash
  sudo dnf install ./Pyure-<versjon>-linux-x64.rpm
  ```
- **Arch Linux**:
  ```bash
  sudo pacman -U ./Pyure-<versjon>-linux-x64.pkg.tar.zst
  ```
- **Portabelt arkiv (alle distribusjonene ovenfor)**:
  Pakk ut `Pyure-<versjon>-linux-x64.tar.gz` og kjør:
  ```bash
  sudo bash install.sh
  ```
  *(eller `bash install.sh --user` for å installere i `~/.local` uten `sudo`)*.

### Lisens

Prosjektet er lisensiert under [MIT-lisensen](LICENSE).
