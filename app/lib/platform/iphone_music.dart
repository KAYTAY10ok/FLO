import 'dart:io';

import 'package:flutter/services.dart';

/// Titre de la bibliothèque Musique de l'iPhone.
class IphoneSong {
  IphoneSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.genre,
    required this.durationMs,
    required this.isProtected,
    required this.isCloud,
    this.dateAdded,
  });

  factory IphoneSong.fromMap(Map<Object?, Object?> m) => IphoneSong(
        id: m['id'] as String,
        title: (m['title'] as String?) ?? '',
        artist: (m['artist'] as String?) ?? '',
        album: (m['album'] as String?) ?? '',
        genre: (m['genre'] as String?) ?? '',
        durationMs: (m['durationMs'] as int?) ?? 0,
        isProtected: (m['protected'] as bool?) ?? true,
        isCloud: (m['cloud'] as bool?) ?? false,
        dateAdded: m['dateAdded'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['dateAdded'] as int),
      );

  final String id;
  final String title;
  final String artist;
  final String album;
  final String genre;
  final int durationMs;

  /// Apple Music (DRM) ou non téléchargé : seule l'app Musique peut le lire.
  final bool isProtected;
  final bool isCloud;
  final DateTime? dateAdded;

  /// FLŌ peut le lire lui-même (fondu, égaliseur) après export local.
  bool get playableByFlo => !isProtected && !isCloud;

  /// Estimation de taille après export (AAC ~256 kb/s).
  int get estimatedBytes => (durationMs / 1000 * 256000 / 8).round();
}

class IphoneMusicState {
  const IphoneMusicState({this.id = '', this.title = '', this.artist = '', this.playing = false, this.position = Duration.zero, this.duration = Duration.zero});
  final String id;
  final String title;
  final String artist;
  final bool playing;
  final Duration position;
  final Duration duration;
}

/// Accès à la bibliothèque Musique de l'iPhone et à l'app Musique.
class IphoneMusic {
  const IphoneMusic._();
  static const _channel = MethodChannel('flo/system');

  static bool get available => Platform.isIOS;

  /// 'authorized', 'denied', 'restricted', 'notDetermined'.
  static Future<String> authorize() async => await _channel.invokeMethod<String>('mediaAuthorize') ?? 'unknown';

  static Future<List<IphoneSong>> songs() async {
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('mediaSongs') ?? const [];
    return raw.map(IphoneSong.fromMap).toList();
  }

  /// Exporte des titres non protégés vers [dir] ; retourne les chemins créés
  /// et le nombre d'échecs.
  static Future<(List<String>, int)> export(List<String> ids, String dir) async {
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('mediaExport', {'ids': ids, 'dir': dir}) ?? const [];
    final paths = [for (final r in raw) if (r['path'] is String) r['path'] as String];
    return (paths, raw.length - paths.length);
  }

  /// Joue des titres (Apple Music compris) dans l'app Musique, hors ligne s'ils sont téléchargés.
  static Future<void> playInMusicApp(List<String> ids, {int start = 0}) =>
      _channel.invokeMethod('systemPlay', {'ids': ids, 'start': start});

  static Future<void> control(String action) => _channel.invokeMethod('systemControl', {'action': action});

  static Future<IphoneMusicState> state() async {
    final m = await _channel.invokeMapMethod<String, Object?>('systemState') ?? const {};
    return IphoneMusicState(
      id: (m['id'] as String?) ?? '',
      title: (m['title'] as String?) ?? '',
      artist: (m['artist'] as String?) ?? '',
      playing: (m['playing'] as bool?) ?? false,
      position: Duration(milliseconds: (m['positionMs'] as int?) ?? 0),
      duration: Duration(milliseconds: (m['durationMs'] as int?) ?? 0),
    );
  }
}
