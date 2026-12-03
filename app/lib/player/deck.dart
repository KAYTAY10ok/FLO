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
  MediaKitDeck() : _player = Player(configuration: const PlayerConfiguration(title: 'FLŌ', logLevel: MPVLogLevel.error));

  final Player _player;
  String _filters = '';

  bool _audioOnly = false;

  @override
  Future<void> open(String path, {bool play = false}) async {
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
    if (_filters.isNotEmpty) await setFilters(_filters);
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) => _player.setVolume((volume.clamp(0.0, 1.0)) * 100);

  @override
  Future<void> setFilters(String filters) async {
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
  Stream<String> get errorStream => _player.stream.error;

  @override
  Future<void> dispose() => _player.dispose();
}
