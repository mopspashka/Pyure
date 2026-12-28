import 'dart:async';

import 'package:dbus/dbus.dart';

import '../../../core/models/track.dart';
import '../../../core/utils/audio_formats.dart';
import 'system_media_bridge.dart';

/// Реализация [SystemMediaBridge] для Linux поверх D-Bus MPRIS v2
/// (`org.mpris.MediaPlayer2.pyure`).
///
/// Обеспечивает управление с аппаратных медиа-кнопок клавиатуры/гарнитуры
/// и отображение трека с обложкой в виджетах GNOME, KDE Plasma, Waybar и др.
class LinuxMprisMediaBridge implements SystemMediaBridge {
  LinuxMprisMediaBridge._(this._client, this._object);

  static const String _busName = 'org.mpris.MediaPlayer2.pyure';

  final DBusClient _client;
  final _PyureMprisObject _object;

  static Future<SystemMediaBridge> initialize() async {
    DBusClient? client;
    try {
      client = DBusClient.session();
      final obj = _PyureMprisObject();
      await client.registerObject(obj).timeout(const Duration(seconds: 3));
      final reply = await client
          .requestName(_busName)
          .timeout(const Duration(seconds: 3));
      if (reply != DBusRequestNameReply.primaryOwner &&
          reply != DBusRequestNameReply.alreadyOwner) {
        await client.close();
        return NoopSystemMediaBridge();
      }
      return LinuxMprisMediaBridge._(client, obj);
    } catch (_) {
      try {
        await client?.close();
      } catch (_) {}
      return NoopSystemMediaBridge();
    }
  }

  @override
  void bindCallbacks(MediaControlCallbacks callbacks) {
    _object.callbacks = callbacks;
  }

  @override
  Future<void> activateAudioSession() async {}

  @override
  Future<void> updateTrackMetadata(Track? track, Duration duration) async {
    try {
      await _object.updateMetadata(track, duration);
    } catch (_) {}
  }

  @override
  Future<void> updatePlaybackState({
    required bool hasTrack,
    required bool isPlaying,
    required bool isLoading,
    required Duration position,
  }) async {
    try {
      await _object.updatePlaybackState(
        hasTrack: hasTrack,
        isPlaying: isPlaying,
        position: position,
      );
    } catch (_) {}
  }

  @override
  Future<void> stopAndDismiss() async {}

  @override
  Future<void> dispose() async {
    try {
      await _client.releaseName(_busName);
    } catch (_) {}
    try {
      await _client.close();
    } catch (_) {}
  }
}

class _PyureMprisObject extends DBusObject {
  _PyureMprisObject() : super(DBusObjectPath('/org/mpris/MediaPlayer2'));

  static const String _rootInterface = 'org.mpris.MediaPlayer2';
  static const String _playerInterface = 'org.mpris.MediaPlayer2.Player';

  MediaControlCallbacks? callbacks;

  String _playbackStatus = 'Stopped';
  Duration _position = Duration.zero;
  DateTime _positionUpdatedAt = DateTime.now();
  Map<String, DBusValue> _metadata = const {};
  String? _lastTrackKey;
  Duration? _lastTrackDuration;

  int _currentPositionUs() {
    var us = _position.inMicroseconds;
    if (_playbackStatus == 'Playing') {
      us += DateTime.now().difference(_positionUpdatedAt).inMicroseconds;
    }
    return us < 0 ? 0 : us;
  }

  Future<void> updateMetadata(Track? track, Duration duration) async {
    if (track == null) {
      if (_metadata.isEmpty && _lastTrackKey == null) return;
      _lastTrackKey = null;
      _lastTrackDuration = null;
      _metadata = const {};
      await _emitPlayerPropertiesChanged({'Metadata': _buildMetadataDict()});
      return;
    }

    final validDur = duration > Duration.zero
        ? duration
        : Duration(milliseconds: track.durationMs);
    if (_lastTrackKey == track.sourceUri && _lastTrackDuration == validDur) {
      return;
    }
    _lastTrackKey = track.sourceUri;
    _lastTrackDuration = validDur;

    final trackIdHash = track.sourceUri.hashCode & 0x7fffffff;
    final map = <String, DBusValue>{
      'mpris:trackid': DBusObjectPath('/com/pyure/player/track/$trackIdHash'),
      'xesam:title': DBusString(track.title),
      'xesam:artist': DBusArray.string([track.artist]),
      'xesam:album': DBusString(track.album),
    };
    if (validDur > Duration.zero) {
      map['mpris:length'] = DBusInt64(validDur.inMicroseconds);
    }
    final art = track.artworkPath;
    if (art != null && art.isNotEmpty && !isAssetArtworkPath(art)) {
      final artUri = isRemoteHttpSource(art)
          ? art
          : Uri.file(art).toString();
      map['mpris:artUrl'] = DBusString(artUri);
    }

    _metadata = map;
    await _emitPlayerPropertiesChanged({'Metadata': _buildMetadataDict()});
  }

  Future<void> updatePlaybackState({
    required bool hasTrack,
    required bool isPlaying,
    required Duration position,
  }) async {
    final prevUs = _currentPositionUs();
    final nextStatus = !hasTrack
        ? 'Stopped'
        : (isPlaying ? 'Playing' : 'Paused');
    final seeked =
        hasTrack && (prevUs - position.inMicroseconds).abs() > 2000000;
    _position = position;
    _positionUpdatedAt = DateTime.now();
    if (nextStatus != _playbackStatus) {
      _playbackStatus = nextStatus;
      await _emitPlayerPropertiesChanged({
        'PlaybackStatus': DBusString(_playbackStatus),
      });
    }
    if (seeked) {
      await emitSignal(
        _playerInterface,
        'Seeked',
        [DBusInt64(position.inMicroseconds)],
      );
    }
  }

  DBusDict _buildMetadataDict() => DBusDict.stringVariant(_metadata);

  Future<void> _emitPlayerPropertiesChanged(
    Map<String, DBusValue> changed,
  ) async {
    await emitPropertiesChanged(
      _playerInterface,
      changedProperties: changed,
    );
  }

  @override
  List<DBusIntrospectInterface> introspect() {
    return [
      DBusIntrospectInterface(
        _rootInterface,
        properties: [
          DBusIntrospectProperty('CanQuit', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('CanRaise', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('HasTrackList', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('Identity', DBusSignature('s'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('DesktopEntry', DBusSignature('s'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('SupportedUriSchemes', DBusSignature('as'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('SupportedMimeTypes', DBusSignature('as'), access: DBusPropertyAccess.read),
        ],
      ),
      DBusIntrospectInterface(
        _playerInterface,
        methods: [
          DBusIntrospectMethod('Play'),
          DBusIntrospectMethod('Pause'),
          DBusIntrospectMethod('PlayPause'),
          DBusIntrospectMethod('Stop'),
          DBusIntrospectMethod('Next'),
          DBusIntrospectMethod('Previous'),
          DBusIntrospectMethod(
            'Seek',
            args: [DBusIntrospectArgument(DBusSignature('x'), DBusArgumentDirection.in_, name: 'Offset')],
          ),
          DBusIntrospectMethod(
            'SetPosition',
            args: [
              DBusIntrospectArgument(DBusSignature('o'), DBusArgumentDirection.in_, name: 'TrackId'),
              DBusIntrospectArgument(DBusSignature('x'), DBusArgumentDirection.in_, name: 'Position'),
            ],
          ),
        ],
        properties: [
          DBusIntrospectProperty('PlaybackStatus', DBusSignature('s'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('Rate', DBusSignature('d'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('Metadata', DBusSignature('a{sv}'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('Volume', DBusSignature('d'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('Position', DBusSignature('x'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('MinimumRate', DBusSignature('d'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('MaximumRate', DBusSignature('d'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('CanGoNext', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('CanGoPrevious', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('CanPlay', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('CanPause', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('CanSeek', DBusSignature('b'), access: DBusPropertyAccess.read),
          DBusIntrospectProperty('CanControl', DBusSignature('b'), access: DBusPropertyAccess.read),
        ],
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface == _rootInterface) {
      return DBusMethodSuccessResponse();
    }
    if (methodCall.interface == _playerInterface) {
      final cb = callbacks;
      switch (methodCall.name) {
        case 'Play':
          if (cb != null) unawaited(cb.onPlay());
          return DBusMethodSuccessResponse();
        case 'Pause':
          if (cb != null) unawaited(cb.onPause());
          return DBusMethodSuccessResponse();
        case 'PlayPause':
          if (cb != null) {
            if (_playbackStatus == 'Playing') {
              unawaited(cb.onPause());
            } else {
              unawaited(cb.onPlay());
            }
          }
          return DBusMethodSuccessResponse();
        case 'Stop':
          if (cb != null) unawaited(cb.onStop());
          return DBusMethodSuccessResponse();
        case 'Next':
          if (cb != null) unawaited(cb.onNext());
          return DBusMethodSuccessResponse();
        case 'Previous':
          if (cb != null) unawaited(cb.onPrevious());
          return DBusMethodSuccessResponse();
        case 'Seek':
          if (cb != null && methodCall.values.isNotEmpty) {
            final offsetUs = methodCall.values.first.asInt64();
            final targetUs = (_currentPositionUs() + offsetUs).clamp(
              0,
              1 << 62,
            );
            unawaited(cb.onSeek(Duration(microseconds: targetUs)));
          }
          return DBusMethodSuccessResponse();
        case 'SetPosition':
          if (cb != null && methodCall.values.length >= 2) {
            final posUs = methodCall.values[1].asInt64();
            if (posUs >= 0) {
              unawaited(cb.onSeek(Duration(microseconds: posUs)));
            }
          }
          return DBusMethodSuccessResponse();
      }
    }
    return DBusMethodErrorResponse.unknownMethod();
  }

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    final map = _propertiesForInterface(interface);
    final value = map[name];
    if (value == null) return DBusMethodErrorResponse.unknownProperty();
    return DBusGetPropertyResponse(value);
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    return DBusGetAllPropertiesResponse(_propertiesForInterface(interface));
  }

  Map<String, DBusValue> _propertiesForInterface(String interface) {
    if (interface == _rootInterface) {
      return {
        'CanQuit': const DBusBoolean(false),
        'CanRaise': const DBusBoolean(false),
        'HasTrackList': const DBusBoolean(false),
        'Identity': const DBusString('Pyure'),
        'DesktopEntry': const DBusString('pyure'),
        'SupportedUriSchemes': DBusArray.string(const ['file']),
        'SupportedMimeTypes': DBusArray.string(const [
          'audio/mpeg',
          'audio/flac',
          'audio/ogg',
          'audio/mp4',
          'audio/wav',
          'audio/opus',
          'audio/x-ape',
          'audio/x-wavpack',
        ]),
      };
    }
    if (interface == _playerInterface) {
      return {
        'PlaybackStatus': DBusString(_playbackStatus),
        'Rate': const DBusDouble(1.0),
        'Metadata': _buildMetadataDict(),
        'Volume': const DBusDouble(1.0),
        'Position': DBusInt64(_currentPositionUs()),
        'MinimumRate': const DBusDouble(1.0),
        'MaximumRate': const DBusDouble(1.0),
        'CanGoNext': const DBusBoolean(true),
        'CanGoPrevious': const DBusBoolean(true),
        'CanPlay': const DBusBoolean(true),
        'CanPause': const DBusBoolean(true),
        'CanSeek': const DBusBoolean(true),
        'CanControl': const DBusBoolean(true),
      };
    }
    return const {};
  }
}
