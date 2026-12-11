import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:smtc_windows/smtc_windows.dart';

import '../core/models.dart';
import '../player/player_controller.dart';

/// Relie le lecteur aux commandes du système :
/// - iOS : écran verrouillé, Centre de contrôle, AirPods, CarPlay basique
///   (audio_service) + session audio (interruptions, débranchement casque) ;
/// - Windows : System Media Transport Controls (touches multimédia, overlay).
abstract class SystemMedia {
  static Future<SystemMedia?> attach(PlayerController player) async {
    if (kIsWeb) return null;
    try {
      if (Platform.isIOS || Platform.isMacOS || Platform.isAndroid) return await _AppleSystemMedia.create(player);
      if (Platform.isWindows) return await _WindowsSystemMedia.create(player);
    } catch (e) {
      debugPrint('Commandes système indisponibles : $e');
    }
    return null;
  }

  void dispose();
}

// --------------------------------------------------------------------- iOS

class _FloAudioHandler extends BaseAudioHandler with SeekHandler {
  _FloAudioHandler(this.player);
  final PlayerController player;

  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> stop() => player.pause();
  @override
  Future<void> skipToNext() => player.next();
  @override
  Future<void> skipToPrevious() => player.previous();
  @override
  Future<void> seek(Duration position) => player.seek(position);
  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final want = shuffleMode != AudioServiceShuffleMode.none;
    if (want != player.queue.shuffle) player.toggleShuffle();
  }
}

class _AppleSystemMedia implements SystemMedia {
  _AppleSystemMedia(this.player, this.handler, this.session);

  final PlayerController player;
  final _FloAudioHandler handler;
  final AudioSession session;
  final _subs = <StreamSubscription<dynamic>>[];
  int? _lastTrackId;
  bool _resumeAfterInterruption = false;
  DateTime _lastPush = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<_AppleSystemMedia> create(PlayerController player) async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    final handler = await AudioService.init(
      builder: () => _FloAudioHandler(player),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'app.flo.music.playback',
        androidNotificationChannelName: 'Lecture FLŌ',
        androidNotificationOngoing: true,
        androidNotificationIcon: 'drawable/ic_stat_flo',
      ),
    );
    final m = _AppleSystemMedia(player, handler, session);
    m._listen();
    return m;
  }

  void _listen() {
    player.addListener(_push);
    player.position.addListener(_pushPosition);
    _subs.add(session.interruptionEventStream.listen((e) {
      if (e.begin) {
        if (e.type != AudioInterruptionType.duck && player.playing) {
          _resumeAfterInterruption = true;
          player.pause();
        }
      } else if (_resumeAfterInterruption && e.type == AudioInterruptionType.pause) {
        _resumeAfterInterruption = false;
        player.play();
      } else {
        _resumeAfterInterruption = false;
      }
    }));
    // Casque débranché / Bluetooth déconnecté : pause, comme le veut l'usage iOS.
    _subs.add(session.becomingNoisyEventStream.listen((_) => player.pause()));
    _push();
  }

  void _pushPosition() {
    // La position est extrapolée par le système ; on ne la renvoie que toutes les 5 s.
    if (DateTime.now().difference(_lastPush) > const Duration(seconds: 5)) _pushState();
  }

  void _push() {
    final t = player.current;
    if (t != null && (t.id != _lastTrackId || handler.mediaItem.value?.duration != player.duration)) {
      _lastTrackId = t.id;
      handler.mediaItem.add(_mediaItem(t));
    }
    _pushState();
    if (player.playing) session.setActive(true);
  }

  MediaItem _mediaItem(Track t) {
    final art = player.library.paths.artworkFile(t.artwork);
    return MediaItem(
      id: '${t.id}',
      title: t.title,
      artist: t.displayArtist,
      album: t.album,
      duration: player.duration,
      artUri: art == null ? null : Uri.file(art),
    );
  }

  void _pushState() {
    _lastPush = DateTime.now();
    handler.playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        player.playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {MediaAction.seek, MediaAction.setShuffleMode},
      processingState: player.current == null ? AudioProcessingState.idle : AudioProcessingState.ready,
      playing: player.playing,
      updatePosition: player.position.value,
      shuffleMode: player.queue.shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    ));
  }

  @override
  void dispose() {
    player.removeListener(_push);
    player.position.removeListener(_pushPosition);
    for (final s in _subs) {
      s.cancel();
    }
  }
}

// ----------------------------------------------------------------- Windows

class _WindowsSystemMedia implements SystemMedia {
  _WindowsSystemMedia(this.player, this.smtc);

  final PlayerController player;
  final SMTCWindows smtc;
  StreamSubscription<PressedButton>? _sub;
  int? _lastTrackId;
  bool? _lastPlaying;
  DateTime _lastTimeline = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<_WindowsSystemMedia> create(PlayerController player) async {
    await SMTCWindows.initialize();
    final smtc = SMTCWindows(
      config: const SMTCConfig(
        fastForwardEnabled: false,
        nextEnabled: true,
        pauseEnabled: true,
        playEnabled: true,
        rewindEnabled: false,
        prevEnabled: true,
        stopEnabled: true,
      ),
    );
    final m = _WindowsSystemMedia(player, smtc);
    m._sub = smtc.buttonPressStream.listen((b) {
      switch (b) {
        case PressedButton.play:
          player.play();
        case PressedButton.pause:
        case PressedButton.stop:
          player.pause();
        case PressedButton.next:
          player.next();
        case PressedButton.previous:
          player.previous();
        default:
          break;
      }
    });
    player.addListener(m._push);
    player.position.addListener(m._timeline);
    m._push();
    return m;
  }

  void _push() {
    final t = player.current;
    if (t == null) return;
    if (t.id != _lastTrackId) {
      _lastTrackId = t.id;
      final art = player.library.paths.artworkFile(t.artwork);
      smtc.updateMetadata(MusicMetadata(
        title: t.title,
        artist: t.displayArtist,
        album: t.album,
        albumArtist: t.albumArtist,
        thumbnail: art == null ? null : Uri.file(art).toString(),
      ));
      _timeline(force: true);
    }
    if (_lastPlaying != player.playing) {
      _lastPlaying = player.playing;
      smtc.setPlaybackStatus(player.playing ? PlaybackStatus.playing : PlaybackStatus.paused);
    }
  }

  void _timeline({bool force = false}) {
    if (!force && DateTime.now().difference(_lastTimeline) < const Duration(seconds: 2)) return;
    _lastTimeline = DateTime.now();
    final d = player.duration.inMilliseconds;
    smtc.updateTimeline(PlaybackTimeline(
      startTimeMs: 0,
      endTimeMs: d,
      positionMs: player.position.value.inMilliseconds,
      minSeekTimeMs: 0,
      maxSeekTimeMs: d,
    ));
  }

  @override
  void dispose() {
    _sub?.cancel();
    player.removeListener(_push);
    player.position.removeListener(_timeline);
    smtc.dispose();
  }
}
