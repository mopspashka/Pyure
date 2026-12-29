<div align="center">

<img src="docs/banner.png" alt="Pyure" width="100%" />

# Pyure

[![Release](https://img.shields.io/github/v/release/mopspashka/Pyure?label=release)](https://github.com/mopspashka/Pyure/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/mopspashka/Pyure/ci.yml?label=CI)](https://github.com/mopspashka/Pyure/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/mopspashka/Pyure)](LICENSE)

[English](#en) · [Русский](#ru)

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

- **Library:** multiple music folders, fast silent auto-sync on startup, local SQLite cache, `.cue` sheet parsing (`UTF-8`, `UTF-16`, `Windows-1251`), embedded and folder artwork (`cover.jpg` / `folder.jpg`), filename fallback when tags are missing, high-resolution artwork rendering everywhere, and automatic grouping of single-track albums into **"Singles"** with the crisp Pyure icon cover while keeping per-track artist and artwork (including singles-collection albums like `Artist - Singles`).
- **Navigation:** Albums, Tracks, and More (Folders, Search, folder management), customizable menu (pin Folders or Search via More → Add), artist screen on artist name tap, fast `A–Z / А–Я` alphabet scrollbar, full-resolution artwork viewer.
- **Search:** instant local search (case-insensitive artist, track title, and album filters).
- **Equalizer & audio:** built-in 10-band equalizer right inside the player with custom sliders, automatic anti-clipping preamp, and presets (*Standard*, *Ballads & Acoustic*, *Heavy Metal & Grindcore*, *Black / Raw Metal*, *Rock*, *Bass & Electronic*, *Vocal & Speech*, *Night*), True Gapless Playback, ReplayGain (`Album` / `Track` / `Off`), output device selection (`libmpv`), live format / bit-depth / sample-rate / bitrate badge, sleep timer, Linux MPRIS v2 media controls, auto-pause on headphone disconnect/removal, strict pause (resumes **only** via Play in the app or notification — never from picking up/re-inserting earbuds or headset buttons), sharp-square **2×2 Android home screen widget** (full album cover + bottom progress bar, tap opens current track without toggling playback), and a mobile-only **Close app** button for full shutdown.
- **Languages & appearance:** 20 interface languages sorted alphabetically (Arabic, Belarusian, Czech, English, Finnish, French, German, Icelandic, Italian, Japanese, Kazakh, Norwegian, Polish, Portuguese, Russian, Spanish, Swedish, Ukrainian, Uzbek, Vietnamese); selectable original-quality photo backdrops or pure black background (clean nameless tiles in Settings); in-app updates from GitHub Releases with `SHA-256` verification.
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

- **Библиотека:** несколько папок с музыкой, быстрый тихий автоподхват новых файлов при запуске, локальная база SQLite, разбор `.cue`-листов (`UTF-8`, `UTF-16`, `Windows-1251`), встроенные и локальные обложки (`cover.jpg` / `folder.jpg`) в высоком качестве, чтение артиста и названия из имени файла при пустых тегах, объединение одиночных треков из альбомов с 1 песней в альбом **«Отдельное»** с HD-обложкой иконки приложения (как и для сборников синглов вроде `Исполнитель - Синглы`), но с сохранением обложки и исполнителя каждого трека внутри.
- **Навигация:** Альбомы, Треки и «Ещё» (Папки, Поиск, управление папками), настройка меню (закрепление Папок или Поиска через «Ещё → Добавить»), переход к исполнителю по нажатию на имя, быстрый алфавитный скролл `A–Z / А–Я`, полноэкранный просмотр обложек в оригинальном качестве.
- **Поиск:** мгновенный поиск по своей библиотеке (по исполнителю, названию трека и альбому, без учёта регистра и `ё/е`).
- **Эквалайзер и звук:** встроенный 10-полосный эквалайзер с отдельной мини-кнопкой прямо в плеере, ручной настройкой и авто-преампом против клиппинга, а также готовыми пресетами (*Обычные треки*, *Баллады / Акустика*, *Тяжёлый метал / Грайндкор*, *Блэк / Сырой метал*, *Рок*, *Бас / Электроника*, *Вокал / Речь*, *Ночной режим*), True Gapless Playback, ReplayGain (`По альбому` / `По треку` / `Выкл`), выбор устройства аудиовывода (`libmpv`), отображение формата, битности, частоты и битрейта трека в плеере, таймер сна, MPRIS v2 на Linux, автопауза при снятии/отключении наушников, строгая пауза (отжимается **только** кнопкой в приложении или в уведомлении — не при поднятии/надевании наушника), квадратный **виджет 2×2 на рабочий стол Android** (обложка + полоска прогресса, нажатие открывает текущий трек) и кнопка полного закрытия приложения на телефоне.
- **Языки и оформление:** 20 языков интерфейса в алфавитном порядке (включая русский, английский, беларуский, украинский, французский, финский, немецкий, польский, шведский, исландский, испанский, итальянский, португальский, чешский, казахский, узбекский, вьетнамский, арабский, японский и норвежский); выбор из двух фотофонов в оригинальном качестве или чисто чёрного фона (без названий); встроенная проверка обновлений с GitHub Releases и сверкой `SHA-256`.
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
