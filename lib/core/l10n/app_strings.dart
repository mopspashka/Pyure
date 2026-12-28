import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/library/data/metadata_fallback_resolver.dart';
import '../../features/library/presentation/library_provider.dart';
import '../../features/navigation/presentation/navigation_provider.dart';
import '../../features/player/domain/equalizer_models.dart';
import '../models/album.dart';
import '../models/album_sort_order.dart';
import '../models/audio_output_device.dart';
import '../models/track_sort_order.dart';
import '../preferences/app_preferences.dart';
import 'app_translations.dart';

/// Поддерживаемые языки интерфейса Pyure (строго в алфавитном порядке:
/// латиница A–Z → кириллица А–Я → арабский → японский).
enum AppLanguage {
  cs(code: 'cs', nativeName: 'Čeština', locale: Locale('cs')),
  de(code: 'de', nativeName: 'Deutsch', locale: Locale('de')),
  en(code: 'en', nativeName: 'English', locale: Locale('en')),
  es(code: 'es', nativeName: 'Español', locale: Locale('es')),
  fr(code: 'fr', nativeName: 'Français', locale: Locale('fr')),
  is_(code: 'is', nativeName: 'Íslenska', locale: Locale('is')),
  it(code: 'it', nativeName: 'Italiano', locale: Locale('it')),
  nb(code: 'nb', nativeName: 'Norsk (Bokmål)', locale: Locale('nb')),
  uz(code: 'uz', nativeName: 'Oʻzbekcha', locale: Locale('uz')),
  pl(code: 'pl', nativeName: 'Polski', locale: Locale('pl')),
  pt(code: 'pt', nativeName: 'Português', locale: Locale('pt')),
  fi(code: 'fi', nativeName: 'Suomi', locale: Locale('fi')),
  sv(code: 'sv', nativeName: 'Svenska', locale: Locale('sv')),
  vi(code: 'vi', nativeName: 'Tiếng Việt', locale: Locale('vi')),
  be(code: 'be', nativeName: 'Беларуская', locale: Locale('be')),
  kk(code: 'kk', nativeName: 'Қазақша', locale: Locale('kk')),
  ru(code: 'ru', nativeName: 'Русский', locale: Locale('ru')),
  uk(code: 'uk', nativeName: 'Українська', locale: Locale('uk')),
  ar(code: 'ar', nativeName: 'العربية', locale: Locale('ar')),
  ja(code: 'ja', nativeName: '日本語', locale: Locale('ja'));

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
    if (code == null || code.isEmpty) return null;
    if (code == 'no' || code == 'nn') return AppLanguage.nb;
    for (final lang in AppLanguage.values) {
      if (lang.code == code) return lang;
    }
    return null;
  }

  static AppLanguage resolveSystem(Locale? locale) {
    return fromCode(locale?.languageCode) ?? AppLanguage.en;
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

/// Все переводы интерфейса Pyure (20 языков) без кодогенерации.
class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  static AppStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final lang = AppLanguage.fromCode(locale?.languageCode) ?? AppLanguage.en;
    return AppStrings(lang);
  }

  String _t(String key) {
    return kAppTranslations[language.code]?[key] ??
        kAppTranslations['en']?[key] ??
        key;
  }

  String _tf(String key, List<Object> args) {
    var result = _t(key);
    for (var i = 0; i < args.length; i++) {
      result = result.replaceAll('{$i}', args[i].toString());
    }
    return result;
  }

  // --- Navigation & Shell ---

  String tabLabel(AppTab tab) {
    return switch (tab) {
      AppTab.albums => _t('tabAlbums'),
      AppTab.tracks => _t('tabTracks'),
      AppTab.more => _t('tabMore'),
    };
  }

  String get moreTitle => _t('moreTitle');
  String get moreSectionsHeader => _t('moreSectionsHeader');
  String get addToMenuTitle => _t('addToMenuTitle');
  String get addToMenuSubtitle => _t('addToMenuSubtitle');
  String get artistTitle => _t('artistTitle');
  String get viewArtworkFullscreen => _t('viewArtworkFullscreen');
  String get artistNoTracks => _t('artistNoTracks');

  String albumSortLabel(AlbumSortOrder order) {
    return switch (order) {
      AlbumSortOrder.artist => _t('albumSortArtist'),
      AlbumSortOrder.title => _t('albumSortTitle'),
    };
  }

  String trackSortLabel(TrackSortOrder order) {
    return switch (order) {
      TrackSortOrder.title => _t('trackSortTitle'),
      TrackSortOrder.album => _t('trackSortAlbum'),
      TrackSortOrder.addedAt => _t('trackSortAddedAt'),
    };
  }

  String repeatModeLabel(PlaybackRepeatMode mode) {
    return switch (mode) {
      PlaybackRepeatMode.off => _t('repeatOff'),
      PlaybackRepeatMode.one => _t('repeatOne'),
      PlaybackRepeatMode.all => _t('repeatAll'),
    };
  }

  String replayGainLabel(ReplayGainMode mode) {
    return switch (mode) {
      ReplayGainMode.off => _t('rgOff'),
      ReplayGainMode.track => _t('rgTrack'),
      ReplayGainMode.album => _t('rgAlbum'),
    };
  }

  String audioDeviceLabel(AudioOutputDevice dev) {
    if (dev.id == 'auto') return _t('audioDeviceAuto');
    return dev.label;
  }

  // --- Counts & Pluralization ---

  String trackCount(int count) {
    return switch (language) {
      AppLanguage.ru => _slavicPlural(count, 'трек', 'трека', 'треков'),
      AppLanguage.uk => _slavicPlural(count, 'трек', 'треки', 'треків'),
      AppLanguage.be => _slavicPlural(count, 'трэк', 'трэкі', 'трэкаў'),
      AppLanguage.pl => _polishPlural(count, 'utwór', 'utwory', 'utworów'),
      AppLanguage.cs => _czechPlural(count, 'skladba', 'skladby', 'skladeb'),
      AppLanguage.de => count == 1 ? '1 Titel' : '$count Titel',
      AppLanguage.es => count == 1 ? '1 pista' : '$count pistas',
      AppLanguage.fr => count == 1 ? '1 piste' : '$count pistes',
      AppLanguage.is_ => count == 1 ? '1 lag' : '$count lög',
      AppLanguage.it => count == 1 ? '1 brano' : '$count brani',
      AppLanguage.nb || AppLanguage.sv => '$count spor'.replaceAll(
        'spor',
        language == AppLanguage.sv ? 'spår' : 'spor',
      ),
      AppLanguage.pt => count == 1 ? '1 faixa' : '$count faixas',
      AppLanguage.fi => count == 1 ? '1 kappale' : '$count kappaletta',
      AppLanguage.uz => '$count trek',
      AppLanguage.vi => '$count bài',
      AppLanguage.kk => '$count трек',
      AppLanguage.ar => count == 1 ? 'مقطع واحد' : '$count مقاطع',
      AppLanguage.ja => '$count 曲',
      AppLanguage.en => count == 1 ? '1 track' : '$count tracks',
    };
  }

  String albumCountShort(int count) {
    return switch (language) {
      AppLanguage.ru || AppLanguage.uk || AppLanguage.be => '$count альб.',
      AppLanguage.kk => '$count альб.',
      AppLanguage.ja => '$count 枚',
      AppLanguage.ar => '$count ألبوم',
      AppLanguage.vi => '$count album',
      AppLanguage.de => count == 1 ? '1 Album' : '$count Alben',
      AppLanguage.es => count == 1 ? '1 álbum' : '$count álbumes',
      AppLanguage.fr => count == 1 ? '1 album' : '$count albums',
      AppLanguage.it => '$count album',
      AppLanguage.pt => count == 1 ? '1 álbum' : '$count álbuns',
      AppLanguage.pl => _polishPlural(count, 'album', 'albumy', 'albumów'),
      AppLanguage.cs => _czechPlural(count, 'album', 'alba', 'alb'),
      AppLanguage.fi => count == 1 ? '1 albumi' : '$count albumia',
      AppLanguage.is_ => count == 1 ? '1 plata' : '$count plötur',
      AppLanguage.nb || AppLanguage.sv => '$count album',
      AppLanguage.uz => '$count albom',
      AppLanguage.en => count == 1 ? '1 album' : '$count albums',
    };
  }

  String folderCount(int count) {
    return switch (language) {
      AppLanguage.ru => _slavicPlural(count, 'папка', 'папки', 'папок'),
      AppLanguage.uk => _slavicPlural(count, 'папка', 'папки', 'папок'),
      AppLanguage.be => _slavicPlural(count, 'папка', 'папкі', 'папак'),
      AppLanguage.pl => _polishPlural(count, 'folder', 'foldery', 'folderów'),
      AppLanguage.cs => _czechPlural(count, 'složka', 'složky', 'složek'),
      AppLanguage.de => '$count Ordner',
      AppLanguage.es => count == 1 ? '1 carpeta' : '$count carpetas',
      AppLanguage.fr => count == 1 ? '1 dossier' : '$count dossiers',
      AppLanguage.it => count == 1 ? '1 cartella' : '$count cartelle',
      AppLanguage.pt => count == 1 ? '1 pasta' : '$count pastas',
      AppLanguage.fi => count == 1 ? '1 kansio' : '$count kansiota',
      AppLanguage.is_ => count == 1 ? '1 mappa' : '$count möppur',
      AppLanguage.nb => count == 1 ? '1 mappe' : '$count mapper',
      AppLanguage.sv => count == 1 ? '1 mapp' : '$count mappar',
      AppLanguage.uz => '$count jild',
      AppLanguage.vi => '$count thư mục',
      AppLanguage.kk => '$count қапшық',
      AppLanguage.ar => count == 1 ? 'مجلد واحد' : '$count مجلدات',
      AppLanguage.ja => '$count フォルダ',
      AppLanguage.en => count == 1 ? '1 folder' : '$count folders',
    };
  }

  String subfolderCountShort(int count) {
    return switch (language) {
      AppLanguage.ru => '$count подп.',
      AppLanguage.uk => '$count підп.',
      AppLanguage.be => '$count падп.',
      AppLanguage.nb => count == 1 ? '1 undermappe' : '$count undermapper',
      _ => folderCount(count),
    };
  }

  String playlistsCountLabel(int count) {
    return switch (language) {
      AppLanguage.ru => 'Плейлистов: $count',
      AppLanguage.uk => 'Плейлистів: $count',
      AppLanguage.be => 'Плэйлістаў: $count',
      AppLanguage.nb => count == 1 ? '1 spilleliste' : '$count spillelister',
      AppLanguage.sv => count == 1 ? '1 spellista' : '$count spellistor',
      AppLanguage.de => count == 1 ? '1 Playlist' : '$count Playlists',
      AppLanguage.es => count == 1 ? '1 lista' : '$count listas',
      AppLanguage.fr => count == 1 ? '1 playlist' : '$count playlists',
      AppLanguage.it => '$count playlist',
      AppLanguage.pt => count == 1 ? '1 playlist' : '$count playlists',
      AppLanguage.pl => _polishPlural(
        count,
        'playlista',
        'playlisty',
        'playlist',
      ),
      AppLanguage.cs => _czechPlural(
        count,
        'playlist',
        'playlisty',
        'playlistů',
      ),
      AppLanguage.fi => count == 1 ? '1 soittolista' : '$count soittolistaa',
      AppLanguage.is_ => count == 1 ? '1 lagalisti' : '$count lagalistar',
      AppLanguage.uz => '$count pleylist',
      AppLanguage.vi => '$count playlist',
      AppLanguage.kk => '$count плейлист',
      AppLanguage.ar => '$count قوائم',
      AppLanguage.ja => '$count 件',
      AppLanguage.en => count == 1 ? '1 playlist' : '$count playlists',
    };
  }

  String _slavicPlural(int n, String one, String few, String many) {
    final mod100 = n % 100;
    final mod10 = n % 10;
    if (mod100 >= 11 && mod100 <= 14) return '$n $many';
    if (mod10 == 1) return '$n $one';
    if (mod10 >= 2 && mod10 <= 4) return '$n $few';
    return '$n $many';
  }

  String _polishPlural(int n, String one, String few, String many) {
    if (n == 1) return '$n $one';
    final mod100 = n % 100;
    final mod10 = n % 10;
    if (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)) {
      return '$n $few';
    }
    return '$n $many';
  }

  String _czechPlural(int n, String one, String few, String many) {
    if (n == 1) return '$n $one';
    if (n >= 2 && n <= 4) return '$n $few';
    return '$n $many';
  }

  // --- Common actions ---

  String get settings => _t('settings');
  String get close => _t('close');
  String get cancel => _t('cancel');
  String get save => _t('save');
  String get create => _t('create');
  String get delete => _t('delete');
  String get rename => _t('rename');
  String get clear => _t('clear');
  String get retry => _t('retry');
  String get play => _t('play');
  String get playTooltip => _t('playTooltip');
  String get pauseTooltip => _t('pauseTooltip');
  String get previousTrack => _t('previousTrack');
  String get nextTrack => _t('nextTrack');
  String get actions => _t('actions');
  String get dismiss => _t('dismiss');
  String get later => _t('later');
  String get open => _t('open');
  String get collapse => _t('collapse');
  String get off => _t('off');

  // --- App Shell & Sidebar ---

  String get noFolderSelected => _t('noFolderSelected');
  String get pickMusicFolder => _t('pickMusicFolder');
  String get addMusicFolder => _t('addMusicFolder');
  String get addFolderShort => _t('addFolderShort');
  String get refreshLibrary => _t('refreshLibrary');
  String get refreshShort => _t('refreshShort');
  String get scanning => _t('scanning');
  String get checkUpdates => _t('checkUpdates');
  String updateAvailableTooltip(String version) =>
      _tf('updateAvailableTooltip', [version]);
  String sidebarFoldersSummary(int count, String firstName) {
    if (count <= 0) return noFolderSelected;
    if (count == 1) return firstName;
    return '$firstName (+${count - 1})';
  }

  String downloadingPercent(int pct) => _tf('downloadingPercent', [pct]);
  String versionLabel(String v) => _tf('versionLabel', [v]);
  String bannerDownloading(String v, String pctSuffix) =>
      _tf('bannerDownloading', [v, pctSuffix]);
  String get bannerInstallPermission => _t('bannerInstallPermission');
  String get install => _t('install');
  String bannerUpdateAvailable(String v) => _tf('bannerUpdateAvailable', [v]);
  String get updateAction => _t('updateAction');

  // --- Albums & Tracks ---

  String get albumsTitle => _t('albumsTitle');
  String get tracksTitle => _t('tracksTitle');
  String get singlesAlbumTitle => _t('singlesAlbumTitle');
  String get variousArtistsLabel => _t('variousArtistsLabel');
  String albumDisplayTitle(Album album) =>
      album.key == MetadataFallbackResolver.singlesAlbumKey
      ? singlesAlbumTitle
      : album.title;
  String albumDisplayArtist(Album album) =>
      album.artist == MetadataFallbackResolver.variousArtists
      ? variousArtistsLabel
      : album.artist;
  String get noAudioFoundTitle => _t('noAudioFoundTitle');
  String get pickFolderDescription => _t('pickFolderDescription');
  String noAudioInFolderDescription(String folderName) =>
      _tf('noAudioInFolderDescription', [folderName]);
  String scanProgressCount(int processed, int total) =>
      _tf('scanProgressCount', [processed, total]);
  String get searchingAudioFiles => _t('searchingAudioFiles');
  String get noIndexedTracks => _t('noIndexedTracks');
  String get pickFolderAndRescanHint => _t('pickFolderAndRescanHint');
  String tracksLoadError(Object error) => _tf('tracksLoadError', [error]);
  String get albumEmpty => _t('albumEmpty');
  String get addAlbumToPlaylist => _t('addAlbumToPlaylist');

  // --- Folders Tab ---

  String get foldersTitle => _t('foldersTitle');
  String get libraryRootName => _t('libraryRootName');
  String get rootFolderFallback => _t('rootFolderFallback');
  String get upOneLevel => _t('upOneLevel');
  String get addFolderToPlaylist => _t('addFolderToPlaylist');
  String get playFolder => _t('playFolder');
  String get foldersEmptyTitle => _t('foldersEmptyTitle');
  String get foldersEmptySubtitle => _t('foldersEmptySubtitle');

  // --- Mini Player & Now Playing ---

  String get nothingPlaying => _t('nothingPlaying');
  String get pickTrackHint => _t('pickTrackHint');
  String get nowPlayingHeader => _t('nowPlayingHeader');
  String get addToPlaylist => _t('addToPlaylist');
  String get sleepTimer => _t('sleepTimer');
  String get goToAlbum => _t('goToAlbum');

  // --- Sleep Timer ---

  String get disable => _t('disable');
  String minutesChip(int min) => _tf('minutesChip', [min]);
  String get afterCurrentTrack => _t('afterCurrentTrack');
  String get plusTenMinutes => _t('plusTenMinutes');
  String get untilEndCompact => _t('untilEndCompact');
  String get stopAfterCurrentTrack => _t('stopAfterCurrentTrack');
  String sleepRemaining(String formatted) => _tf('sleepRemaining', [formatted]);

  // --- Playlists ---

  String get playlistsTitle => _t('playlistsTitle');
  String get playlistsSubtitleEmpty => _t('playlistsSubtitleEmpty');
  String get newPlaylist => _t('newPlaylist');
  String get newShort => _t('newShort');
  String get playlistNameHint => _t('playlistNameHint');
  String get renamePlaylist => _t('renamePlaylist');
  String get importM3uDialogTitle => _t('importM3uDialogTitle');
  String get importM3uShort => _t('importM3uShort');
  String get importM3uFull => _t('importM3uFull');
  String get exportM3u8DialogTitle => _t('exportM3u8DialogTitle');
  String get exportM3u8 => _t('exportM3u8');
  String importedPlaylistSnack(String name, int matched, int total) =>
      _tf('importedPlaylistSnack', [name, matched, total]);
  String exportedFileSnack(String fileName) =>
      _tf('exportedFileSnack', [fileName]);
  String playlistSavedSnack(String fileName) =>
      _tf('playlistSavedSnack', [fileName]);
  String get playlistNoTracksSnack => _t('playlistNoTracksSnack');
  String get noSavedPlaylists => _t('noSavedPlaylists');
  String get noSavedPlaylistsHint => _t('noSavedPlaylistsHint');
  String get createPlaylist => _t('createPlaylist');
  String get libraryHasNoTracksSnack => _t('libraryHasNoTracksSnack');
  String get addTrack => _t('addTrack');
  String loadError(Object error) => _tf('loadError', [error]);
  String get playlistEmpty => _t('playlistEmpty');
  String get playlistEmptyHint => _t('playlistEmptyHint');
  String get removeFromPlaylist => _t('removeFromPlaylist');
  String get addTrackToPlaylistTitle => _t('addTrackToPlaylistTitle');
  String get filterByTitleOrArtistHint => _t('filterByTitleOrArtistHint');
  String createdPlaylistSnack(String name, int count) =>
      _tf('createdPlaylistSnack', [name, trackCount(count)]);
  String addedToPlaylistSnack(String name, int count) =>
      _tf('addedToPlaylistSnack', [name, trackCount(count)]);
  String get noPlaylistsPickerHint => _t('noPlaylistsPickerHint');

  // --- Search Tab ---

  String get searchTitle => _t('searchTitle');
  String get searchByArtist => _t('searchByArtist');
  String get searchByTitle => _t('searchByTitle');
  String get searchByAlbum => _t('searchByAlbum');
  String get offlineSearchEmptyTitle => _t('offlineSearchEmptyTitle');
  String get offlineSearchEmptySubtitle => _t('offlineSearchEmptySubtitle');
  String searchError(Object err) => _tf('searchError', [err]);
  String nothingFoundForQuery(String query) =>
      _tf('nothingFoundForQuery', [query]);
  String albumsCountHeader(int count) => _tf('albumsCountHeader', [count]);
  String tracksCountHeader(int count) => _tf('tracksCountHeader', [count]);
  String get offlineHintArtist => _t('offlineHintArtist');
  String get offlineHintTitle => _t('offlineHintTitle');
  String get offlineHintAlbum => _t('offlineHintAlbum');
  String get offlineHintAll => _t('offlineHintAll');

  // --- Settings Sheet ---

  String get musicFoldersSection => _t('musicFoldersSection');
  String get removeFolderTooltip => _t('removeFolderTooltip');
  String get languageSection => _t('languageSection');
  String get backdropSection => _t('backdropSection');
  String backdropLabel(BackdropStyle style) {
    return switch (style) {
      BackdropStyle.sevastopolPier => _t('backdropSevastopolPier'),
      BackdropStyle.sevastopolBay => _t('backdropSevastopolBay'),
      BackdropStyle.none => _t('backdropNone'),
    };
  }
  String get closeApp => _t('closeApp');

  String get replayGainTitle => _t('replayGainTitle');
  String get replayGainSubtitle => _t('replayGainSubtitle');
  String get audioOutputTitle => _t('audioOutputTitle');
  String get audioOutputSubtitle => _t('audioOutputSubtitle');
  String get updates => _t('updates');

  // --- Update Dialog ---

  String get updateDialogTitle => _t('updateDialogTitle');
  String currentVersionLabel(String v) => _tf('currentVersionLabel', [v]);
  String get checkingForUpdates => _t('checkingForUpdates');
  String get upToDateMessage => _t('upToDateMessage');
  String versionAvailable(String v) => _tf('versionAvailable', [v]);
  String get sha256Verified => _t('sha256Verified');
  String get androidInstallPermissionGuide =>
      _t('androidInstallPermissionGuide');
  String fileSavedAt(String path) => _tf('fileSavedAt', [path]);
  String get portableUpdateHint => _t('portableUpdateHint');
  String get windowsInstallerHint => _t('windowsInstallerHint');
  String get androidApkHint => _t('androidApkHint');
  String get installUpdate => _t('installUpdate');
  String get openFolder => _t('openFolder');
  String get openGitHub => _t('openGitHub');
  String get downloadPackage => _t('downloadPackage');
  String get downloadPortableZip => _t('downloadPortableZip');
  String get downloadAndUpdate => _t('downloadAndUpdate');
  String get downloadAndInstall => _t('downloadAndInstall');
  String get checkAgain => _t('checkAgain');
  String formatMb(int bytes) {
    final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
    return _tf('mbFormat', [mb]);
  }

  String downloadProgress(int receivedBytes, int totalBytes, double? progress) {
    final received = formatMb(receivedBytes);
    if (totalBytes <= 0) {
      return _tf('downloadProgressUnknown', [received]);
    }
    final total = formatMb(totalBytes);
    final pct = ((progress ?? 0) * 100).round();
    return _tf('downloadProgress', [received, total, pct]);
  }

  // --- Equalizer ---

  String get equalizer => _t('equalizer');
  String get equalizerReset => _t('equalizerReset');
  String equalizerPresetLabel(EqualizerPreset preset) {
    return switch (preset) {
      EqualizerPreset.off => _t('eqOff'),
      EqualizerPreset.standard => _t('eqStandard'),
      EqualizerPreset.ballads => _t('eqBallads'),
      EqualizerPreset.heavyMetal => _t('eqHeavyMetal'),
      EqualizerPreset.rawBlackMetal => _t('eqRawBlackMetal'),
      EqualizerPreset.rock => _t('eqRock'),
      EqualizerPreset.bassBoost => _t('eqBassBoost'),
      EqualizerPreset.vocal => _t('eqVocal'),
      EqualizerPreset.night => _t('eqNight'),
      EqualizerPreset.custom => _t('eqCustom'),
    };
  }

  String equalizerPresetDescription(EqualizerPreset preset) {
    return switch (preset) {
      EqualizerPreset.off => _t('eqDescOff'),
      EqualizerPreset.standard => _t('eqDescStandard'),
      EqualizerPreset.ballads => _t('eqDescBallads'),
      EqualizerPreset.heavyMetal => _t('eqDescHeavyMetal'),
      EqualizerPreset.rawBlackMetal => _t('eqDescRawBlackMetal'),
      EqualizerPreset.rock => _t('eqDescRock'),
      EqualizerPreset.bassBoost => _t('eqDescBassBoost'),
      EqualizerPreset.vocal => _t('eqDescVocal'),
      EqualizerPreset.night => _t('eqDescNight'),
      EqualizerPreset.custom => _t('eqDescCustom'),
    };
  }
}
