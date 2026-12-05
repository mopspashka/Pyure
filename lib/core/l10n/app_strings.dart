import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/library/presentation/library_provider.dart';
import '../../features/navigation/presentation/navigation_provider.dart';
import '../../features/online/data/online_music_service.dart';
import '../models/album_sort_order.dart';
import '../models/audio_output_device.dart';
import '../models/track_sort_order.dart';
import '../preferences/app_preferences.dart';

/// Поддерживаемые языки интерфейса Pyure.
enum AppLanguage {
  ru(code: 'ru', nativeName: 'Русский', locale: Locale('ru')),
  en(code: 'en', nativeName: 'English', locale: Locale('en')),
  nb(code: 'nb', nativeName: 'Norsk (Bokmål)', locale: Locale('nb'));

  const AppLanguage({
    required this.code,
    required this.nativeName,
    required this.locale,
  });

  final String code;
  final String nativeName;
  final Locale locale;

  static AppLanguage? fromCode(String? raw) {
    final code = raw?.trim().toLowerCase();
    return switch (code) {
      'ru' => AppLanguage.ru,
      'en' => AppLanguage.en,
      'nb' || 'no' || 'nn' => AppLanguage.nb,
      _ => null,
    };
  }

  static AppLanguage resolveSystem(Locale? locale) {
    final code = locale?.languageCode.toLowerCase();
    return switch (code) {
      'ru' => AppLanguage.ru,
      'nb' || 'no' || 'nn' => AppLanguage.nb,
      _ => AppLanguage.en,
    };
  }
}

class AppLanguageNotifier extends Notifier<AppLanguage> {
  @override
  AppLanguage build() {
    final prefs = ref.watch(appPreferencesProvider);
    final saved = AppLanguage.fromCode(prefs.getAppLanguageCode());
    if (saved != null) return saved;
    final systemLocale = WidgetsBinding.instance.platformDispatcher.locale;
    return AppLanguage.resolveSystem(systemLocale);
  }

  Future<void> setLanguage(AppLanguage language) async {
    if (state == language) return;
    state = language;
    await ref.read(appPreferencesProvider).setAppLanguageCode(language.code);
  }
}

final appLanguageProvider = NotifierProvider<AppLanguageNotifier, AppLanguage>(
  AppLanguageNotifier.new,
);

/// Все переводы интерфейса Pyure (RU / EN / Norsk Bokmål) без кодогенерации.
class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  static AppStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final lang = AppLanguage.fromCode(locale?.languageCode) ?? AppLanguage.en;
    return AppStrings(lang);
  }

  String _pick(String ru, String en, String nb) {
    return switch (language) {
      AppLanguage.ru => ru,
      AppLanguage.en => en,
      AppLanguage.nb => nb,
    };
  }

  // --- Navigation & Shell ---

  String tabLabel(AppTab tab) {
    return switch (tab) {
      AppTab.albums => _pick('Альбомы', 'Albums', 'Album'),
      AppTab.tracks => _pick('Треки', 'Tracks', 'Spor'),
      AppTab.more => _pick('Ещё', 'More', 'Mer'),
    };
  }

  String get moreTitle => _pick('Ещё', 'More', 'Mer');
  String get moreSectionsHeader => _pick('Разделы', 'Sections', 'Seksjoner');
  String get artistTitle => _pick('Исполнитель', 'Artist', 'Artist');
  String get viewArtworkFullscreen => _pick(
    'Открыть обложку во весь экран',
    'View artwork fullscreen',
    'Vis omslag i fullskjerm',
  );
  String get openArtistTooltip =>
      _pick('Перейти к исполнителю', 'Go to artist', 'Gå til artist');
  String get artistNoTracks => _pick(
    'У этого исполнителя нет треков в библиотеке',
    'No tracks by this artist in your library',
    'Ingen spor av denne artisten i biblioteket',
  );

  String searchScopeLabel(SearchScope scope) {
    return switch (scope) {
      SearchScope.offline => _pick('Оффлайн', 'Offline', 'Frakoblet'),
      SearchScope.online => _pick('Онлайн', 'Online', 'På nett'),
    };
  }

  String albumSortLabel(AlbumSortOrder order) {
    return switch (order) {
      AlbumSortOrder.artist => _pick(
        'По исполнителю',
        'By artist',
        'Etter artist',
      ),
      AlbumSortOrder.title => _pick('По названию', 'By title', 'Etter tittel'),
    };
  }

  String trackSortLabel(TrackSortOrder order) {
    return switch (order) {
      TrackSortOrder.title => _pick('По названию', 'By title', 'Etter tittel'),
      TrackSortOrder.album => _pick('По альбому', 'By album', 'Etter album'),
      TrackSortOrder.addedAt => _pick(
        'По дате добавления',
        'Date added',
        'Dato lagt til',
      ),
    };
  }

  String repeatModeLabel(PlaybackRepeatMode mode) {
    return switch (mode) {
      PlaybackRepeatMode.off => _pick(
        'Повтор выкл',
        'Repeat off',
        'Gjentakelse av',
      ),
      PlaybackRepeatMode.one => _pick(
        'Повтор трека',
        'Repeat track',
        'Gjenta spor',
      ),
      PlaybackRepeatMode.all => _pick(
        'Повтор альбома / списка',
        'Repeat album / queue',
        'Gjenta album / liste',
      ),
    };
  }

  String replayGainLabel(ReplayGainMode mode) {
    return switch (mode) {
      ReplayGainMode.off => _pick('Выкл', 'Off', 'Av'),
      ReplayGainMode.track => _pick('По треку', 'Track', 'Spor'),
      ReplayGainMode.album => _pick('По альбому', 'Album', 'Album'),
    };
  }

  String onlinePlatformLabel(OnlineMusicPlatform platform) {
    return switch (platform) {
      OnlineMusicPlatform.all => _pick('Все площадки', 'All', 'Alle'),
      OnlineMusicPlatform.archive => 'Archive.org',
      OnlineMusicPlatform.audius => 'Audius',
      OnlineMusicPlatform.openverse => 'Openverse (CC)',
      OnlineMusicPlatform.ccmixter => 'ccMixter',
      OnlineMusicPlatform.funkwhale => 'Funkwhale',
      OnlineMusicPlatform.hearthis => 'HearThis.at',
      OnlineMusicPlatform.wikimedia => 'Wikimedia',
      OnlineMusicPlatform.radio => _pick(
        'Радио (LIVE)',
        'Radio (LIVE)',
        'Radio (LIVE)',
      ),
      OnlineMusicPlatform.somafm => 'SomaFM (LIVE)',
      OnlineMusicPlatform.itunes => _pick(
        'iTunes (30с)',
        'iTunes (30s)',
        'iTunes (30s)',
      ),
    };
  }

  String audioDeviceLabel(AudioOutputDevice dev) {
    if (dev.id == 'auto') {
      return _pick('Системное (авто)', 'System default', 'Systemstandard');
    }
    return dev.label;
  }

  // --- Counts & Pluralization ---

  String trackCount(int count) {
    return switch (language) {
      AppLanguage.ru => _ruPlural(count, 'трек', 'трека', 'треков'),
      AppLanguage.en => count == 1 ? '1 track' : '$count tracks',
      AppLanguage.nb => '$count spor',
    };
  }

  String albumCountShort(int count) {
    return switch (language) {
      AppLanguage.ru => '$count альб.',
      AppLanguage.en => count == 1 ? '1 album' : '$count albums',
      AppLanguage.nb => '$count album',
    };
  }

  String folderCount(int count) {
    return switch (language) {
      AppLanguage.ru => _ruPlural(count, 'папка', 'папки', 'папок'),
      AppLanguage.en => count == 1 ? '1 folder' : '$count folders',
      AppLanguage.nb => count == 1 ? '1 mappe' : '$count mapper',
    };
  }

  String subfolderCountShort(int count) {
    return switch (language) {
      AppLanguage.ru => '$count подп.',
      AppLanguage.en => count == 1 ? '1 folder' : '$count folders',
      AppLanguage.nb => count == 1 ? '1 undermappe' : '$count undermapper',
    };
  }

  String playlistsCountLabel(int count) {
    return switch (language) {
      AppLanguage.ru => 'Плейлистов: $count',
      AppLanguage.en => count == 1 ? '1 playlist' : '$count playlists',
      AppLanguage.nb => count == 1 ? '1 spilleliste' : '$count spillelister',
    };
  }

  String _ruPlural(int n, String one, String few, String many) {
    final mod100 = n % 100;
    final mod10 = n % 10;
    if (mod100 >= 11 && mod100 <= 14) return '$n $many';
    if (mod10 == 1) return '$n $one';
    if (mod10 >= 2 && mod10 <= 4) return '$n $few';
    return '$n $many';
  }

  // --- Common actions ---

  String get settings => _pick('Настройки', 'Settings', 'Innstillinger');
  String get close => _pick('Закрыть', 'Close', 'Lukk');
  String get cancel => _pick('Отмена', 'Cancel', 'Avbryt');
  String get save => _pick('Сохранить', 'Save', 'Lagre');
  String get create => _pick('Создать', 'Create', 'Opprett');
  String get delete => _pick('Удалить', 'Delete', 'Slett');
  String get rename => _pick('Переименовать', 'Rename', 'Gi nytt navn');
  String get clear => _pick('Очистить', 'Clear', 'Tøm');
  String get retry => _pick('Повторить', 'Retry', 'Prøv igjen');
  String get play => _pick('Слушать', 'Play', 'Spill av');
  String get playTooltip => _pick('Воспроизвести', 'Play', 'Spill av');
  String get pauseTooltip => _pick('Пауза', 'Pause', 'Pause');
  String get previousTrack =>
      _pick('Предыдущий трек', 'Previous track', 'Forrige spor');
  String get nextTrack => _pick('Следующий трек', 'Next track', 'Neste spor');
  String get actions => _pick('Действия', 'Actions', 'Handlinger');
  String get dismiss => _pick('Скрыть', 'Dismiss', 'Skjul');
  String get later => _pick('Позже', 'Later', 'Senere');
  String get open => _pick('Открыть', 'Open', 'Åpne');
  String get collapse => _pick('Свернуть', 'Minimize', 'Minimer');
  String get off => _pick('Выкл', 'Off', 'Av');

  // --- App Shell & Sidebar ---

  String get noFolderSelected =>
      _pick('Папка не выбрана', 'No folder selected', 'Ingen mappe valgt');
  String get pickMusicFolder => _pick(
    'Выбрать папку с музыкой',
    'Select music folder',
    'Velg musikkmappe',
  );
  String get addMusicFolder => _pick(
    'Добавить папку с музыкой',
    'Add music folder',
    'Legg til musikkmappe',
  );
  String get addFolderShort =>
      _pick('Добавить папку', 'Add folder', 'Legg til mappe');
  String get refreshLibrary =>
      _pick('Обновить библиотеку', 'Rescan library', 'Skann bibliotek på nytt');
  String get refreshShort => _pick('Обновить', 'Rescan', 'Oppdater');
  String get scanning => _pick('Сканирование...', 'Scanning...', 'Skanner...');
  String get checkUpdates =>
      _pick('Проверить обновления', 'Check for updates', 'Se etter oppdateringer');
  String updateAvailableTooltip(String version) => _pick(
    'Доступно обновление $version',
    'Update $version available',
    'Oppdatering $version tilgjengelig',
  );
  String sidebarFoldersSummary(int count, String firstName) {
    if (count <= 0) return noFolderSelected;
    if (count == 1) return firstName;
    return _pick(
      '$firstName (+${count - 1})',
      '$firstName (+${count - 1})',
      '$firstName (+${count - 1})',
    );
  }
  String downloadingPercent(int pct) => _pick(
    'Загрузка $pct%',
    'Downloading $pct%',
    'Laster ned $pct%',
  );
  String versionLabel(String v) => _pick('Версия $v', 'Version $v', 'Versjon $v');
  String bannerDownloading(String v, String pctSuffix) => _pick(
    'Скачивание Pyure $v$pctSuffix...',
    'Downloading Pyure $v$pctSuffix...',
    'Laster ned Pyure $v$pctSuffix...',
  );
  String get bannerInstallPermission => _pick(
    'Разрешите установку в настройках Android и нажмите «Установить»',
    'Allow app installs in Android settings, then tap Install',
    'Tillat installasjon i Android-innstillinger og trykk Installer',
  );
  String get install => _pick('Установить', 'Install', 'Installer');
  String bannerUpdateAvailable(String v) => _pick(
    'Доступно обновление Pyure $v',
    'Pyure $v update available',
    'Oppdatering til Pyure $v tilgjengelig',
  );
  String get updateAction => _pick('Обновить', 'Update', 'Oppdater');

  // --- Albums & Tracks ---

  String get albumsTitle => _pick('Альбомы', 'Albums', 'Album');
  String get tracksTitle => _pick('Треки', 'Tracks', 'Spor');
  String get noAudioFoundTitle => _pick(
    'Аудиофайлы не найдены',
    'No audio files found',
    'Ingen lydfiler funnet',
  );
  String get pickFolderDescription => _pick(
    'Укажите папку с музыкой (MP3, FLAC, ALAC, OGG, Opus, M4A, WAV, WMA, APE, WV, DSF и др.). Теги, обложки и кэш хранятся локально.',
    'Choose a folder with your music (MP3, FLAC, ALAC, OGG, Opus, M4A, WAV, WMA, APE, WV, DSF, etc.). Tags, artwork, and cache stay local.',
    'Velg en mappe med musikken din (MP3, FLAC, ALAC, OGG, Opus, M4A, WAV, WMA, APE, WV, DSF m.fl.). Tagger, omslag og hurtigbuffer lagres lokalt.',
  );
  String noAudioInFolderDescription(String folderName) => _pick(
    'В выбранных папках («$folderName») не найдено поддерживаемых аудиофайлов. Добавьте другую папку или обновите библиотеку.',
    'No supported audio files were found in "$folderName". Add another folder or rescan the library.',
    'Ingen støttede lydfiler ble funnet i «$folderName». Legg til en annen mappe eller skann biblioteket på nytt.',
  );
  String scanProgressCount(int processed, int total) => _pick(
    'Сканирование: $processed из $total',
    'Scanning: $processed of $total',
    'Skanner: $processed av $total',
  );
  String get searchingAudioFiles => _pick(
    'Поиск аудиофайлов...',
    'Searching for audio files...',
    'Søker etter lydfiler...',
  );
  String get noIndexedTracks => _pick(
    'Нет проиндексированных треков',
    'No indexed tracks',
    'Ingen indekserte spor',
  );
  String get pickFolderAndRescanHint => _pick(
    'Выберите папку с музыкой и обновите библиотеку',
    'Select a music folder and rescan the library',
    'Velg en musikkmappe og oppdater biblioteket',
  );
  String tracksLoadError(Object error) => _pick(
    'Ошибка загрузки треков: $error',
    'Failed to load tracks: $error',
    'Kunne ikke laste spor: $error',
  );
  String get albumEmpty => _pick(
    'В этом альбоме нет треков',
    'No tracks in this album',
    'Ingen spor i dette albumet',
  );
  String get addAlbumToPlaylist => _pick(
    'Добавить альбом в плейлист',
    'Add album to playlist',
    'Legg til album i spilleliste',
  );

  // --- Folders Tab ---

  String get foldersTitle => _pick('Папки', 'Folders', 'Mapper');
  String get libraryRootName => _pick('Библиотека', 'Library', 'Bibliotek');
  String get rootFolderFallback =>
      _pick('Корневая папка', 'Root folder', 'Rotmappe');
  String get upOneLevel =>
      _pick('На уровень вверх', 'Up one level', 'Opp ett nivå');
  String get addFolderToPlaylist => _pick(
    'Добавить папку в плейлист',
    'Add folder to playlist',
    'Legg til mappe i spilleliste',
  );
  String get playFolder => _pick('Слушать папку', 'Play folder', 'Spill mappe');
  String get foldersEmptyTitle => _pick(
    'Папки появятся после сканирования',
    'Folders will appear after scanning',
    'Mapper vises etter skanning',
  );
  String get foldersEmptySubtitle => _pick(
    'Выберите корневую папку с музыкой — здесь появится точная структура подпапок.',
    'Select a root music folder to browse its exact directory tree here.',
    'Velg en musikkmappe for å bla i den nøyaktige mappestrukturen her.',
  );

  // --- Mini Player & Now Playing ---

  String get nothingPlaying => _pick(
    'Ничего не воспроизводится',
    'Nothing playing',
    'Ingenting spilles av',
  );
  String get pickTrackHint => _pick(
    'Выберите трек из библиотеки',
    'Select a track from your library',
    'Velg et spor fra biblioteket',
  );
  String get nowPlayingHeader =>
      _pick('СЕЙЧАС ИГРАЕТ', 'NOW PLAYING', 'SPILLER NÅ');
  String get addToPlaylist =>
      _pick('Добавить в плейлист', 'Add to playlist', 'Legg til i spilleliste');
  String get sleepTimer => _pick('Таймер сна', 'Sleep timer', 'Søvntimer');
  String get removeFromOnline =>
      _pick('Убрать из «Онлайн»', 'Remove from Online', 'Fjern fra På nett');
  String get addToOnline =>
      _pick('Добавить в «Онлайн»', 'Add to Online', 'Legg til i På nett');
  String get goToAlbum => _pick('На альбом', 'Go to album', 'Gå til album');

  // --- Sleep Timer ---

  String get disable => _pick('Отключить', 'Turn off', 'Slå av');
  String minutesChip(int min) => _pick('$min мин', '$min min', '$min min');
  String get afterCurrentTrack => _pick(
    'После текущего трека',
    'After current track',
    'Etter gjeldende spor',
  );
  String get plusTenMinutes => _pick('+10 мин', '+10 min', '+10 min');
  String get untilEndCompact => _pick('До конца', 'End of track', 'Til slutt');
  String get stopAfterCurrentTrack => _pick(
    'Остановка после текущего трека',
    'Stop after current track',
    'Stopp etter gjeldende spor',
  );
  String sleepRemaining(String formatted) => _pick(
    'Осталось: $formatted',
    'Remaining: $formatted',
    'Gjenstår: $formatted',
  );

  // --- Online Tab ---

  String get onlineTitle => _pick('Онлайн', 'Online', 'På nett');
  String get onlineSubtitleEmpty => _pick(
    'Добавленные онлайн-треки',
    'Saved online tracks',
    'Lagrede nettspor',
  );
  String get findTracks => _pick('Найти треки', 'Find tracks', 'Finn spor');
  String get filterSavedTracksHint => _pick(
    'Фильтр по добавленным трекам...',
    'Filter saved tracks...',
    'Filtrer lagrede spor...',
  );
  String get onlineEmptyTitle => _pick(
    'Онлайн-библиотека пока пуста',
    'Your online library is empty',
    'Nettbiblioteket er tomt',
  );
  String get onlineEmptySubtitle => _pick(
    'Ищите музыку на 10 открытых площадках (Archive.org, Audius, Openverse CC, ccMixter, Funkwhale, HearThis.at, Wikimedia, Радио, SomaFM, iTunes) — добавленные треки появятся здесь.',
    'Search music across 10 open catalogs (Archive.org, Audius, Openverse CC, ccMixter, Funkwhale, HearThis.at, Wikimedia, Radio, SomaFM, iTunes) — saved tracks will appear here.',
    'Søk etter musikk på 10 åpne kataloger (Archive.org, Audius, Openverse CC, ccMixter, Funkwhale, HearThis.at, Wikimedia, Radio, SomaFM, iTunes) – lagrede spor vises her.',
  );
  String get goToOnlineSearch => _pick(
    'Перейти к онлайн-поиску',
    'Go to online search',
    'Gå til nettsøk',
  );
  String onlineFilterEmpty(String query) => _pick(
    'Ничего не найдено в «Онлайн» по запросу «$query»',
    'No matches in Online for "$query"',
    'Ingen treff i På nett for «$query»',
  );
  String removedFromOnlineSnack(String title) => _pick(
    'Удалено из «Онлайн»: $title',
    'Removed from Online: $title',
    'Fjernet fra På nett: $title',
  );
  String addedToOnlineSnack(String title) => _pick(
    'Добавлено во вкладку «Онлайн»: $title',
    'Added to Online: $title',
    'Lagt til i På nett: $title',
  );

  // --- Playlists ---

  String get playlistsTitle => _pick('Плейлисты', 'Playlists', 'Spillelister');
  String get playlistsSubtitleEmpty => _pick(
    'Локальные плейлисты и M3U/M3U8',
    'Local playlists and M3U/M3U8',
    'Lokale spillelister og M3U/M3U8',
  );
  String get newPlaylist =>
      _pick('Новый плейлист', 'New playlist', 'Ny spilleliste');
  String get newShort => _pick('Новый', 'New', 'Ny');
  String get playlistNameHint =>
      _pick('Название плейлиста', 'Playlist name', 'Navn på spilleliste');
  String get renamePlaylist => _pick(
    'Переименовать плейлист',
    'Rename playlist',
    'Gi spillelisten nytt navn',
  );
  String get importM3uDialogTitle => _pick(
    'Импорт плейлиста M3U / M3U8',
    'Import M3U / M3U8 playlist',
    'Importer M3U / M3U8-spilleliste',
  );
  String get importM3uShort =>
      _pick('Импорт M3U', 'Import M3U', 'Importer M3U');
  String get importM3uFull =>
      _pick('Импорт M3U / M3U8', 'Import M3U / M3U8', 'Importer M3U / M3U8');
  String get exportM3u8DialogTitle => _pick(
    'Экспорт плейлиста M3U8',
    'Export M3U8 playlist',
    'Eksporter M3U8-spilleliste',
  );
  String get exportM3u8 =>
      _pick('Экспорт M3U8', 'Export M3U8', 'Eksporter M3U8');
  String importedPlaylistSnack(String name, int matched, int total) => _pick(
    'Импортирован «$name»: $matched из $total треков',
    'Imported "$name": $matched of $total tracks',
    'Importerte «$name»: $matched av $total spor',
  );
  String exportedFileSnack(String fileName) => _pick(
    'Экспортировано: $fileName',
    'Exported: $fileName',
    'Eksportert: $fileName',
  );
  String playlistSavedSnack(String fileName) => _pick(
    'Плейлист сохранён: $fileName',
    'Playlist saved: $fileName',
    'Spilleliste lagret: $fileName',
  );
  String get playlistNoTracksSnack => _pick(
    'В этом плейлисте пока нет треков',
    'This playlist has no tracks yet',
    'Denne spillelisten har ingen spor ennå',
  );
  String get noSavedPlaylists => _pick(
    'Нет сохранённых плейлистов',
    'No saved playlists',
    'Ingen lagrede spillelister',
  );
  String get noSavedPlaylistsHint => _pick(
    'Создавайте плейлисты локально или импортируйте готовые файлы .m3u / .m3u8.',
    'Create local playlists or import existing .m3u / .m3u8 files.',
    'Opprett lokale spillelister eller importer eksisterende .m3u / .m3u8-filer.',
  );
  String get createPlaylist =>
      _pick('Создать плейлист', 'Create playlist', 'Opprett spilleliste');
  String get libraryHasNoTracksSnack => _pick(
    'В библиотеке пока нет треков',
    'Your library has no tracks yet',
    'Biblioteket har ingen spor ennå',
  );
  String get addTrack => _pick('Добавить трек', 'Add track', 'Legg til spor');
  String loadError(Object error) => _pick(
    'Ошибка загрузки: $error',
    'Load error: $error',
    'Lastefeil: $error',
  );
  String get playlistEmpty =>
      _pick('Плейлист пуст', 'Playlist is empty', 'Spillelisten er tom');
  String get playlistEmptyHint => _pick(
    'Нажмите «+» сверху или добавьте любой трек / альбом через меню плейлистов.',
    'Tap "+" above or add any track or album from the playlist menu.',
    'Trykk på «+» øverst eller legg til et spor eller album fra spillelistemenyen.',
  );
  String get removeFromPlaylist => _pick(
    'Убрать из плейлиста',
    'Remove from playlist',
    'Fjern fra spilleliste',
  );
  String get addTrackToPlaylistTitle => _pick(
    'Добавить трек в плейлист',
    'Add track to playlist',
    'Legg til spor i spilleliste',
  );
  String get filterByTitleOrArtistHint => _pick(
    'Фильтр по названию или артисту...',
    'Filter by title or artist...',
    'Filtrer etter tittel eller artist...',
  );
  String createdPlaylistSnack(String name, int count) => _pick(
    'Создан плейлист «$name» (${trackCount(count)})',
    'Created playlist "$name" (${trackCount(count)})',
    'Opprettet spilleliste «$name» (${trackCount(count)})',
  );
  String addedToPlaylistSnack(String name, int count) => _pick(
    'Добавлено в «$name»: ${trackCount(count)}',
    'Added to "$name": ${trackCount(count)}',
    'Lagt til i «$name»: ${trackCount(count)}',
  );
  String get noPlaylistsPickerHint => _pick(
    'Пока нет плейлистов — создайте первый кнопкой «Новый».',
    'No playlists yet — create your first one with "New".',
    'Ingen spillelister ennå – opprett din første med «Ny».',
  );

  // --- Search Tab ---

  String get searchTitle => _pick('Поиск', 'Search', 'Søk');
  String get searchByArtist =>
      _pick('По исполнителю', 'By artist', 'Etter artist');
  String get searchByTitle => _pick('По названию', 'By title', 'Etter tittel');
  String get quickTagPopular => _pick('Популярное', 'Popular', 'Populært');
  String get offlineSearchEmptyTitle => _pick(
    'Мгновенный оффлайн-поиск',
    'Instant offline search',
    'Umiddelbart frakoblet søk',
  );
  String get offlineSearchEmptySubtitle => _pick(
    'Ищите треки и альбомы по исполнителю или названию в любом регистре',
    'Search tracks and albums by artist or title (case-insensitive)',
    'Søk etter spor og album etter artist eller tittel',
  );
  String searchError(Object err) => _pick(
    'Ошибка поиска: $err',
    'Search error: $err',
    'Søkefeil: $err',
  );
  String nothingFoundForQuery(String query) => _pick(
    'Ничего не найдено по запросу «$query»',
    'Nothing found for "$query"',
    'Ingen treff for «$query»',
  );
  String albumsCountHeader(int count) => _pick(
    'Альбомы ($count)',
    'Albums ($count)',
    'Album ($count)',
  );
  String tracksCountHeader(int count) => _pick(
    'Треки ($count)',
    'Tracks ($count)',
    'Spor ($count)',
  );
  String get onlineSearchHeroTitle => _pick(
    'Поиск по 10 открытым музыкальным площадкам',
    'Search 10 open music catalogs',
    'Søk i 10 åpne musikkataloger',
  );
  String get onlineSearchHeroSubtitle => _pick(
    'Archive.org, Audius, Openverse (CC), ccMixter, Funkwhale, HearThis.at, Wikimedia Commons, Radio Browser, SomaFM и iTunes (30с).',
    'Archive.org, Audius, Openverse (CC), ccMixter, Funkwhale, HearThis.at, Wikimedia Commons, Radio Browser, SomaFM, and iTunes (30s).',
    'Archive.org, Audius, Openverse (CC), ccMixter, Funkwhale, HearThis.at, Wikimedia Commons, Radio Browser, SomaFM og iTunes (30s).',
  );
  String get searchingOnline => _pick(
    'Ищем на бесплатных площадках...',
    'Searching open catalogs...',
    'Søker i åpne kataloger...',
  );
  String get nothingFoundOnline => _pick(
    'Ничего не найдено на выбранных площадках',
    'Nothing found on the selected catalogs',
    'Ingen treff i de valgte katalogene',
  );
  String get offlineHintArtist => _pick(
    'Исполнитель альбома или трека...',
    'Album or track artist...',
    'Album- eller sporartist...',
  );
  String get offlineHintTitle => _pick(
    'Название альбома или трека...',
    'Album or track title...',
    'Album- eller sportittel...',
  );
  String get offlineHintAll => _pick(
    'Трек, исполнителя или альбом...',
    'Track, artist, or album...',
    'Spor, artist eller album...',
  );
  String get onlineHintArtist => _pick(
    'Исполнитель на 10 открытых площадках...',
    'Artist across 10 open catalogs...',
    'Artist i 10 åpne kataloger...',
  );
  String get onlineHintTitle => _pick(
    'Название трека или альбома онлайн...',
    'Online track or album title...',
    'Sportittel eller album på nett...',
  );
  String get onlineHintAll => _pick(
    'Трек, группа или радио (10 площадок)...',
    'Track, artist, or radio (10 catalogs)...',
    'Spor, band eller radio (10 kataloger)...',
  );
  String get searchOnlineTooltip =>
      _pick('Найти онлайн', 'Search online', 'Søk på nett');

  // --- Settings Sheet ---

  String get musicFoldersSection =>
      _pick('Папки с музыкой', 'Music folders', 'Musikkmapper');
  String get musicFoldersHint => _pick(
    'Вы можете добавить несколько папок — все треки объединяются в общую библиотеку.',
    'Add one or more folders — all tracks are combined into a single library.',
    'Legg til én eller flere mapper – alle spor samles i ett felles bibliotek.',
  );
  String get removeFolderTooltip =>
      _pick('Удалить папку', 'Remove folder', 'Fjern mappe');
  String get languageSection =>
      _pick('Язык интерфейса', 'Language', 'Språk');
  String get replayGainTitle => _pick(
    'ReplayGain (нормализация громкости)',
    'ReplayGain (loudness normalization)',
    'ReplayGain (lydstyrkenormalisering)',
  );
  String get replayGainSubtitle => _pick(
    'Выравнивает громкость между разными альбомами и треками по встроенным тегам без сжатия динамики.',
    'Balances volume across albums and tracks using embedded tags without dynamic compression.',
    'Utjevner lydstyrken mellom album og spor ved hjelp av innebygde tagger uten dynamisk komprimering.',
  );
  String get audioOutputTitle => _pick(
    'Устройство аудиовывода',
    'Audio output device',
    'Lydenhet for utgang',
  );
  String get audioOutputSubtitle => _pick(
    'Прямой выбор звуковой карты, наушников или внешнего ЦАП через libmpv.',
    'Directly select your sound card, headphones, or external DAC via libmpv.',
    'Velg lydkort, hodetelefoner eller ekstern DAC direkte via libmpv.',
  );
  String get updates => _pick('Обновления', 'Updates', 'Oppdateringer');
  String get aboutPortableSubtitle => _pick(
    'Данные и настройки хранятся в pyure_data рядом с exe • Проверка SHA-256',
    'Data and settings are stored in pyure_data next to the exe • SHA-256 verified',
    'Data og innstillinger lagres i pyure_data ved siden av exe • SHA-256-verifisert',
  );
  String get aboutStandardSubtitle => _pick(
    'True Gapless • CUE • ReplayGain • M3U8 • SHA-256 обновления',
    'True Gapless • CUE • ReplayGain • M3U8 • SHA-256 updates',
    'True Gapless • CUE • ReplayGain • M3U8 • SHA-256-oppdateringer',
  );
  String get aboutMinimalSubtitle => _pick(
    'True Gapless • CUE • ReplayGain • M3U8',
    'True Gapless • CUE • ReplayGain • M3U8',
    'True Gapless • CUE • ReplayGain • M3U8',
  );

  // --- Update Dialog ---

  String get updateDialogTitle =>
      _pick('Обновление Pyure', 'Pyure Update', 'Pyure-oppdatering');
  String currentVersionLabel(String v) => _pick(
    'Текущая версия: $v',
    'Current version: $v',
    'Gjeldende versjon: $v',
  );
  String get checkingForUpdates => _pick(
    'Проверяем наличие новой версии...',
    'Checking for a new version...',
    'Ser etter ny versjon...',
  );
  String get upToDateMessage => _pick(
    'У вас установлена последняя версия.',
    'You are using the latest version.',
    'Du har den nyeste versjonen.',
  );
  String versionAvailable(String v) => _pick(
    'Доступна версия $v',
    'Version $v available',
    'Versjon $v tilgjengelig',
  );
  String get sha256Verified =>
      _pick('SHA-256 проверен', 'SHA-256 verified', 'SHA-256 verifisert');
  String get androidInstallPermissionGuide => _pick(
    'Разрешите для Pyure установку приложений из этого источника в настройках Android, затем нажмите «Установить обновление».',
    'Allow Pyure to install apps from this source in Android settings, then tap "Install update".',
    'Tillat at Pyure installerer apper fra denne kilden i Android-innstillinger, og trykk deretter «Installer oppdatering».',
  );
  String fileSavedAt(String path) => _pick(
    'Файл сохранён: $path',
    'File saved: $path',
    'Fil lagret: $path',
  );
  String get portableUpdateHint => _pick(
    'Скачается Portable ZIP-архив с проверкой SHA-256. Распакуйте его поверх текущей папки (папка pyure_data сохранит ваши настройки и базу).',
    'Downloads a SHA-256 verified Portable ZIP archive. Extract it over the current folder (pyure_data preserves your settings and library).',
    'Laster ned et SHA-256-verifisert Portable ZIP-arkiv. Pakk det ut over gjeldende mappe (pyure_data tar vare på innstillinger og bibliotek).',
  );
  String get windowsInstallerHint => _pick(
    'Установщик сам закроет Pyure, обновит файлы и запустит новую версию.',
    'The installer will close Pyure, update files, and launch the new version automatically.',
    'Installasjonsprogrammet lukker Pyure, oppdaterer filene og starter den nye versjonen automatisk.',
  );
  String get androidApkHint => _pick(
    'APK скачается прямо в приложение и откроется системный экран обновления.',
    'The APK will download inside the app and open the system installer.',
    'APK-filen lastes ned i appen og åpner systeminstallasjonen.',
  );
  String get installUpdate =>
      _pick('Установить обновление', 'Install update', 'Installer oppdatering');
  String get openFolder =>
      _pick('Открыть папку', 'Open folder', 'Åpne mappe');
  String get openGitHub =>
      _pick('Открыть GitHub', 'Open GitHub', 'Åpne GitHub');
  String get downloadPackage =>
      _pick('Скачать пакет', 'Download package', 'Last ned pakke');
  String get downloadPortableZip => _pick(
    'Скачать Portable ZIP',
    'Download Portable ZIP',
    'Last ned Portable ZIP',
  );
  String get downloadAndUpdate => _pick(
    'Скачать и обновить',
    'Download and update',
    'Last ned og oppdater',
  );
  String get downloadAndInstall => _pick(
    'Скачать и установить',
    'Download and install',
    'Last ned og installer',
  );
  String get checkAgain =>
      _pick('Проверить снова', 'Check again', 'Sjekk igjen');
  String formatMb(int bytes) {
    final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
    return _pick('$mb МБ', '$mb MB', '$mb MB');
  }
  String downloadProgress(int receivedBytes, int totalBytes, double? progress) {
    final received = formatMb(receivedBytes);
    if (totalBytes <= 0) {
      return _pick(
        'Скачано $received...',
        'Downloaded $received...',
        'Lastet ned $received...',
      );
    }
    final total = formatMb(totalBytes);
    final pct = ((progress ?? 0) * 100).round();
    return _pick(
      'Скачано $received из $total ($pct%)',
      'Downloaded $received of $total ($pct%)',
      'Lastet ned $received av $total ($pct%)',
    );
  }
}
