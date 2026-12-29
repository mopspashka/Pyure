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

Minimalist offline audio player for **Android**, **Windows**, and **Linux**. Strictly local playback — no ads, accounts, tracking, or broad storage permissions.

### Screenshots

![Pyure main menu](docs/screenshots/albums-en.jpg)

| Album | Player |
| :---: | :---: |
| ![Pyure album](docs/screenshots/album-en.jpg) | ![Pyure player](docs/screenshots/player-en.jpg) |

![Pyure tracks](docs/screenshots/tracks-en.png)

### Key Features

#### Audio & Equalizer
- **10-band equalizer** (`31 Hz – 16 kHz`) built right into the player with **Off / On / Custom** modes, **16 genre presets** (*Standard*, *Ballads & Acoustic*, *Heavy Metal & Grindcore*, *Black / Raw Metal*, *Death / Doom Metal*, *Punk / Post-Punk*, *Classic Rock*, *Rock*, *Hip-Hop / Rap*, *Electronic / Synth*, *Bass & Electronic*, *Vocal & Speech*, *Jazz*, *Classical / Orchestra*, *Ambient / Chill*, *Night*), manual sliders, and automatic anti-clipping preamp.
- **Hi-Fi playback engine (`libmpv`)** with True Gapless Playback, ReplayGain (`Album` / `Track` / `Off`), selectable audio output device, and live codec / sample-rate / bit-depth / bitrate badge.
- **Sleep timer** (countdown or stop after the current track) and **Linux MPRIS v2** desktop media controls.

#### Library & Navigation
- **Fast local indexing** across multiple folders with silent startup sync, SQLite cache, `.cue` sheet parsing, max-quality artwork decoding, and filename fallback for missing tags.
- **Automatic "Singles" grouping** merges single-track albums (and singles collections) under a crisp 1024px Pyure icon cover while preserving each track's own artist and cover art.
- **Minimalist square UI** with 3 main tabs (*Albums*, *Tracks*, *More*), pinnable sections (*Folders*, *Search*), a unified top-right **square dropdown menu** (*Settings*, *Rescan*, *Updates*), Artist screen, full-resolution artwork viewer, and `A–Z / А–Я` quick-scroll bar.
- **2×2 Tracks sorting** (*By artist*, *By title*, *By album*, *Date added*) and **single-row instant Search** (*Artist*, *Title*, *Album*, ignoring case and `ё/е`).

#### Android & Privacy
- **Strict privacy:** folder access only via Android Storage Access Framework (SAF / GrapheneOS Storage Scopes).
- **Strict pause:** pauses automatically on headphone disconnect and resumes **only** via Play in the app or notification — never from touching or reinserting earbuds.
- **2×2 sharp-square home screen widget:** unclipped 1:1 album cover shifted upward to align with adjacent icons, spaced progress bar underneath, opens the current track on tap, and adapts to resizing.
- **Full shutdown & reliable updates:** mobile-only **Close app** button that stops playback and clears notifications, plus in-app updates via Android `PackageInstaller.Session` with `SHA-256` verification.

#### Languages & Appearance
- **20 languages** sorted alphabetically (Arabic, Belarusian, Czech, English, Finnish, French, German, Icelandic, Italian, Japanese, Kazakh, Norwegian, Polish, Portuguese, Russian, Spanish, Swedish, Ukrainian, Uzbek, Vietnamese).
- **Customizable background:** choose between two bundled dark photos or pure black, paired with a solid monochrome mini-player.

### Supported Formats

| Type | Formats |
| :--- | :--- |
| **Standard** | `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC` |
| **Lossless** | `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA` |
| **Hi-Res** | `DSD (.dsf / .dff)` *(duration, tags, and cover art for `.dsf`)* |

### Platforms & Installation

Download the latest release from [GitHub Releases](https://github.com/mopspashka/Pyure/releases):

- **Android 7+** (`arm64-v8a`, `armeabi-v7a`, `x86_64`): install `Pyure-<version>-android.apk` and pick your music folders.
- **Windows 10 / 11** (`x64`): run `Pyure-<version>-windows-x64-setup.exe` or extract `Pyure-<version>-windows-x64-portable.zip` (portable data stays in `pyure_data` next to `pyure.exe`).
- **Linux** (`x64`, requires `libmpv` / `mpv`):
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<version>-linux-x64.deb`
  - Fedora *(RPM Fusion Free)*: `sudo dnf install ./Pyure-<version>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<version>-linux-x64.pkg.tar.zst`
  - Portable `.tar.gz`: extract and run `sudo bash install.sh` (or `bash install.sh --user`).

### License

[MIT](LICENSE)

---
<a id="ru"></a>

Минималистичный офлайн-аудиоплеер для **Android**, **Windows** и **Linux**. Работает строго с локальной музыкой — без рекламы, аккаунтов, слежки и лишних разрешений.

### Скриншоты

![Главное меню Pyure](docs/screenshots/albums-ru.jpg)

| Альбом | Плеер |
| :---: | :---: |
| ![Альбом Pyure](docs/screenshots/album-ru.jpg) | ![Плеер Pyure](docs/screenshots/player-ru.jpg) |

![Все треки Pyure](docs/screenshots/tracks-ru.png)

### Основные возможности

#### Звук и эквалайзер
- **10-полосный эквалайзер** (`31 Гц – 16 кГц`) прямо в плеере: 3 режима (**Выкл / Вкл / Свой**), **16 жанровых пресетов** (*Обычные треки*, *Баллады / Акустика*, *Тяжёлый метал / Грайндкор*, *Блэк / Сырой метал*, *Дэт / Дум-метал*, *Панк / Пост-панк*, *Классический рок*, *Рок*, *Хип-хоп / Рэп*, *Электроника / Синт*, *Бас / Электроника*, *Вокал / Речь*, *Джаз*, *Классика / Оркестр*, *Эмбиент / Чилл*, *Ночной режим*), ручная настройка полос и авто-преамп против клиппинга.
- **Аудиодвижок `libmpv`:** True Gapless Playback, ReplayGain (`По альбому` / `По треку` / `Выкл`), выбор устройства аудиовывода и живой бейдж формата, частоты, битности и битрейта.
- **Таймер сна** (по времени или после текущего трека) и интеграция **MPRIS v2** на Linux.

#### Библиотека и навигация
- **Быстрая индексация** нескольких папок с тихой синхронизацией при запуске, кэшем SQLite, поддержкой `.cue`, обложками в максимальном качестве и чтением метаданных из имени файла при пустых тегах.
- **Альбом «Отдельное»:** одиночные треки (и сборники синглов) автоматически группируются с чёткой квадратной обложкой-иконкой Pyure `1024px`, при этом у каждого трека сохраняются свой исполнитель и обложка.
- **Строгий квадратный интерфейс:** 3 основные вкладки (*Альбомы*, *Треки*, *Ещё*), закрепляемые разделы (*Папки*, *Поиск*), единое **квадратное выпадающее меню** справа вверху (*Настройки*, *Пересканировать*, *Обновления*), экран исполнителя, полноэкранный просмотр обложки и быстрый скроллбар `A–Z / А–Я`.
- **Сортировка и поиск:** в «Треках» — 4 варианта в 2 ровные строки (*По исполнителю*, *По названию*, *По альбому*, *По дате добавления*); в «Поиске» — 3 фильтра в один ряд (*По исполнителю*, *По названию*, *По альбому*, без учёта регистра и `ё/е`).

#### Android и приватность
- **Приватность:** доступ только к выбранным папкам через Storage Access Framework (SAF / Storage Scopes на GrapheneOS).
- **Строгая пауза:** автопауза при снятии или отключении наушников; музыка снимается с паузы **только** кнопкой Play в приложении или в уведомлении — не от касания или повторного надевания наушника.
- **Квадратный виджет 2×2:** обложка 1:1 без скруглений, выровненная выше под уровень иконок, и отделённая полоска прогресса снизу; нажатие открывает текущий трек, при сжатии размер адаптируется автоматически.
- **Полное закрытие и обновления:** кнопка **Закрыть приложение** на телефоне полностью останавливает воспроизведение и убирает уведомление, а автообновление работает через `PackageInstaller.Session` с проверкой `SHA-256`.

#### Языки и оформление
- **20 языков интерфейса** в алфавитном порядке (арабский, беларуский, вьетнамский, испанский, исландский, итальянский, казахский, немецкий, норвежский, польский, португальский, русский, узбекский, украинский, финский, французский, чешский, шведский, английский, японский).
- **Выбор фона:** два встроенных тёмных фото или чисто чёрный фон в сочетании со сплошным монохромным мини-плеером.

### Поддерживаемые форматы

| Тип | Форматы |
| :--- | :--- |
| **Обычные** | `MP3`, `AAC`, `M4A`, `M4B`, `OGG`, `Opus`, `WMA`, `MPC` |
| **Lossless** | `FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`, `WavPack (.wv)`, `TTA`, `MKA`, `WebA` |
| **Hi-Res** | `DSD (.dsf / .dff)` *(с чтением длительности, тегов и обложек для `.dsf`)* |

### Платформы и установка

Скачайте последний релиз в [GitHub Releases](https://github.com/mopspashka/Pyure/releases):

- **Android 7+** (`arm64-v8a`, `armeabi-v7a`, `x86_64`): установите `Pyure-<версия>-android.apk` и выберите папки с музыкой.
- **Windows 10 / 11** (`x64`): запустите `Pyure-<версия>-windows-x64-setup.exe` или распакуйте `Pyure-<версия>-windows-x64-portable.zip` (данные хранятся в папке `pyure_data` рядом с `pyure.exe`).
- **Linux** (`x64`, требуется `libmpv` / `mpv`):
  - Debian / Ubuntu: `sudo apt update && sudo apt install ./Pyure-<версия>-linux-x64.deb`
  - Fedora *(RPM Fusion Free)*: `sudo dnf install ./Pyure-<версия>-linux-x64.rpm`
  - Arch Linux: `sudo pacman -U ./Pyure-<версия>-linux-x64.pkg.tar.zst`
  - Портативный `.tar.gz`: распакуйте и выполните `sudo bash install.sh` (или `bash install.sh --user`).

### Лицензия

[MIT](LICENSE)
