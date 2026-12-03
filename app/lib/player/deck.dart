import 'dart:async';

import 'package:media_kit/media_kit.dart';

import '../core/web_agent.dart';

/// Une « platine » : un lecteur audio indépendant. Le contrôleur en utilise
/// deux pour superposer les pistes pendant un fondu AutoRemix.
///
/// Interface séparée de media_kit pour pouvoir tester le contrôleur et,
/// plus tard, brancher le moteur Rust sans toucher au reste de l'app.
abstract class Deck {
  Future<void> open(String path, {bool play = false});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);

  /// Volume linéaire 0..1.
  Future<void> setVolume(double volume);
  Future<void> setFilters(String filters);

  /// Vitesse de lecture (1 = normale), avec correction de hauteur (mode DJ).
  Future<void> setRate(double rate);

  /// Normalisation du volume (ReplayGain des fichiers, sans filtre).
  Future<void> setNormalize(bool on);

  Duration get position;
  Duration get duration;
  bool get playing;

  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get completedStream;
  Stream<String> get errorStream;

  Future<void> dispose();
}

class MediaKitDeck implements Deck {
  MediaKitDeck() : _player = Player(configuration: const PlayerConfiguration(title: 'FLŌ', logLevel: MPVLogLevel.error)) {
    // Sortie audio au format fixe : passer d'un MP3 à un M4A ne la recrée pas.
    // (Sur iPhone, fermer une sortie audio désactive la session audio de toute
    // l'app : l'autre platine se tait et iOS suspend FLŌ en arrière-plan.)
    final pl = _player.platform;
    if (pl is NativePlayer) {
      for (final (k, v) in const [('audio-samplerate', '48000'), ('audio-channels', 'stereo'), ('audio-format', 'float'), ('gapless-audio', 'weak')]) {
        unawaited(pl.setProperty(k, v).catchError((_) {}));
      }
    }
    // Effet refusé par la bibliothèque audio (« Audio filter initialized
    // failed ») : effets retirés, titre relancé au même endroit. Le reste
    // de l'app ne voit pas cette erreur.
    _player.stream.error.listen((e) {
      if (_isFilterError(e)) {
        unawaited(_recoverFromFilters());
      } else {
        _errors.add(e);
      }
    });
  }

  final Player _player;
  String _filters = '';
  String? _path;
  final _errors = StreamController<String>.broadcast();

  /// Effets audio refusés sur cet appareil : plus aucun n'est appliqué.
  static bool filtersUnsupported = false;

  static bool _isFilterError(String e) {
    final m = e.toLowerCase();
    return m.contains('audio filter') || m.contains('af ') || m.contains('lavfi') || m.contains('filter chain');
  }

  bool _recovering = false;
  Future<void> _recoverFromFilters() async {
    if (_recovering) return;
    _recovering = true;
    try {
      filtersUnsupported = true;
      _filters = '';
      final platform = _player.platform;
      if (platform is NativePlayer) {
        try {
          await platform.setProperty('af', '');
        } catch (_) {}
      }
      final path = _path;
      if (path == null) return;
      final at = _player.state.position;
      final wasPlaying = _player.state.playing;
      await _open(path, play: false);
      if (at > Duration.zero) await _player.seek(at);
      if (wasPlaying) await _player.play();
    } finally {
      _recovering = false;
    }
  }

  bool _audioOnly = false;

  @override
  Future<void> open(String path, {bool play = false}) async {
    _path = path;
    await _open(path, play: play);
    if (_filters.isNotEmpty && !filtersUnsupported) await setFilters(_filters);
  }

  /// Un fichier a déjà été chargé : les suivants sont chargés sans « stop ».
  bool _loaded = false;

  Future<void> _open(String path, {bool play = false}) async {
    final native = _player.platform;
    if (_loaded && native is NativePlayer && !path.startsWith('http')) {
      // `open` de media_kit commence par « stop », qui ferme la sortie audio :
      // sur iPhone cela coupe le son de toute l'app. On remplace le fichier.
      try {
        await native.command(['loadfile', path, 'replace']);
        // Après le chargement : l'état de lecture (une fin de titre laisse mpv en pause).
        await native.setProperty('pause', play ? 'no' : 'yes');
        return;
      } catch (_) {
        // Repli : ouverture classique.
      }
    }
    _loaded = true;
    // Son seul : une vidéo (son TikTok tiré d'une vidéo) est lue sans image.
    final platform = _player.platform;
    if (!_audioOnly && platform is NativePlayer) {
      try {
        await platform.setProperty('vid', 'no');
      } catch (_) {}
      _audioOnly = true;
    }
    // Sons en ligne (TikTok) : le CDN attend la page d'origine.
    final remote = path.startsWith('http');
    await _player.open(
      Media(path, httpHeaders: remote ? const {'Referer': 'https://www.tiktok.com/', 'User-Agent': desktopUserAgent} : null),
      play: play,
    );
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  // Une platine arrêtée est mise en pause, fichier gardé : sa sortie audio
  // reste ouverte (la fermer couperait le son de l'autre platine sur iPhone).
  Future<void> stop() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) => _player.setVolume((volume.clamp(0.0, 1.0)) * 100);

  @override
  Future<void> setNormalize(bool on) async {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty('replaygain', on ? 'track' : 'no');
        await platform.setProperty('replaygain-clip', 'no');
      } catch (_) {}
    }
  }

  @override
  Future<void> setFilters(String filters) async {
    if (filtersUnsupported) return;
    _filters = filters;
    final platform = _player.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty('af', filters);
      } catch (_) {
        // Filtre absent de cette build de libmpv : lecture sans traitement.
      }
    }
  }

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Duration get position => _player.state.position;
  @override
  Duration get duration => _player.state.duration;
  @override
  bool get playing => _player.state.playing;
  @override
  Stream<Duration> get positionStream => _player.stream.position;
  @override
  Stream<Duration> get durationStream => _player.stream.duration;
  @override
  Stream<bool> get completedStream => _player.stream.completed;
  @override
  Stream<String> get errorStream => _errors.stream;

  @override
  Future<void> dispose() async {
    await _errors.close();
    await _player.dispose();
  }
}
