/// Modèle de données de FLŌ (V1 locale).
///
/// Correspondance avec le cahier de conception :
/// - `Track` regroupe l'identité musicale, la version et le fichier (Asset) :
///   en V1, chaque fichier local est une version. Les variantes regroupées
///   pointent vers la version de référence via [Track.variantOf].
/// - `SourceRef` se réduit à [Track.path] (source `local`).
library;

import 'dart:convert';

import 'smart_import.dart';

enum Availability { local, missing }

class Track {
  Track({
    required this.id,
    required this.path,
    required this.title,
    this.artist = '',
    this.album = '',
    this.albumArtist = '',
    this.genre = '',
    this.year,
    this.trackNumber,
    this.discNumber,
    this.durationMs = 0,
    this.artwork,
    required this.addedAt,
    this.favorite = false,
    this.playCount = 0,
    this.lastPlayedAt,
    this.fileSize = 0,
    this.format = '',
    this.bitrate,
    this.sampleRate,
    this.lyrics,
    this.variantOf,
    this.excludedFromRemix = false,
    this.ownedCopy = false,
  });

  final int id;

  /// Chemin stocké : absolu, ou `doc:<relatif>` pour les fichiers du dossier
  /// Documents de l'app (le conteneur iOS change de chemin à chaque mise à jour).
  final String path;
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final String genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int durationMs;

  /// Nom de fichier de la pochette dans le cache d'illustrations.
  final String? artwork;
  final DateTime addedAt;
  final bool favorite;
  final int playCount;
  final DateTime? lastPlayedAt;
  final int fileSize;
  final String format;
  final int? bitrate;
  final int? sampleRate;

  /// Paroles intégrées au fichier (texte brut ou LRC).
  final String? lyrics;

  /// Identifiant de la version de référence si ce titre a été regroupé.
  final int? variantOf;
  final bool excludedFromRemix;

  /// Vrai si le fichier est une copie gérée par FLŌ.
  final bool ownedCopy;

  Duration get duration => Duration(milliseconds: durationMs);
  String get displayArtist => artist.isNotEmpty ? artist : albumArtist;
  String get albumKey => '${(albumArtist.isNotEmpty ? albumArtist : artist).toLowerCase()}|${album.toLowerCase()}';

  bool get isLossless => const {'flac', 'wav', 'aiff', 'aif', 'alac', 'ape'}.contains(format);

  Track copyWith({
    bool? favorite,
    int? playCount,
    DateTime? lastPlayedAt,
    int? variantOf,
    bool clearVariant = false,
    bool? excludedFromRemix,
    String? title,
    String? artist,
    String? album,
    String? genre,
  }) =>
      Track(
        id: id,
        path: path,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        albumArtist: albumArtist,
        genre: genre ?? this.genre,
        year: year,
        trackNumber: trackNumber,
        discNumber: discNumber,
        durationMs: durationMs,
        artwork: artwork,
        addedAt: addedAt,
        favorite: favorite ?? this.favorite,
        playCount: playCount ?? this.playCount,
        lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
        fileSize: fileSize,
        format: format,
        bitrate: bitrate,
        sampleRate: sampleRate,
        lyrics: lyrics,
        variantOf: clearVariant ? null : (variantOf ?? this.variantOf),
        excludedFromRemix: excludedFromRemix ?? this.excludedFromRemix,
        ownedCopy: ownedCopy,
      );
}

class Album {
  Album({required this.key, required this.title, required this.artist, required this.tracks});
  final String key;
  final String title;
  final String artist;
  final List<Track> tracks;
  String? get artwork => tracks.map((t) => t.artwork).firstWhere((a) => a != null, orElse: () => null);
  int? get year => tracks.map((t) => t.year).firstWhere((y) => y != null, orElse: () => null);
  Duration get duration => tracks.fold(Duration.zero, (d, t) => d + t.duration);
}

class Artist {
  Artist({required this.name, required this.tracks});
  final String name;
  final List<Track> tracks;
  String? get artwork => tracks.map((t) => t.artwork).firstWhere((a) => a != null, orElse: () => null);
  int get albumCount => tracks.map((t) => t.album.toLowerCase()).toSet().length;
}

class Playlist {
  Playlist({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.trackIds = const [],
  });
  final int id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final List<int> trackIds;
  bool get inTrash => deletedAt != null;
}

/// Liste intelligente : règle locale évaluée à la volée.
enum SmartPlaylistKind { recentlyAdded, mostPlayed, neverPlayed, forgotten, favorites, longTracks }

/// Lien conservé depuis un réseau social, en attente du vrai morceau.
class Find {
  Find({required this.id, required this.url, required this.kind, this.title, this.savedAt, required this.addedAt, this.trackId, this.external, this.caption, this.author, this.thumbnail, this.accountId, this.download});

  /// Miniature (aperçu) et compte d'origine.
  final String? thumbnail;
  final int? accountId;

  /// Téléchargement : null, 'queued', 'running', 'failed:raison'.
  final String? download;
  bool get downloading => download == 'queued' || download == 'running';
  String? get downloadError => download != null && download!.startsWith('failed:') ? download!.substring(7) : null;
  final int id;
  final String url;
  final FindKind kind;
  final String? title;
  final DateTime? savedAt;
  final DateTime addedAt;

  /// Titre de la bibliothèque associé quand le morceau a été trouvé.
  final int? trackId;

  /// Disponible hors de FLŌ, sans retéléchargement : `applemusic:ID|Titre — Artiste`.
  final String? external;
  bool get found => trackId != null || external != null;

  /// Légende et auteur de la vidéo (aperçu public, récupéré sur demande).
  final String? caption;
  final String? author;

  /// Texte à chercher : titre noté, sinon légende.
  String get searchTerm => (title ?? caption ?? '').trim();
  String? get externalId => external?.split('|').first.split(':').last;
  String? get externalLabel => external != null && external!.contains('|') ? external!.split('|').sublist(1).join('|') : null;
}

/// Compte connecté (YouTube par connexion Google, TikTok par export de données).
class Account {
  Account({required this.id, required this.platform, required this.name, this.avatar, this.auth, this.syncedAt});
  final int id;
  final SocialPlatform platform;
  final String name;
  final String? avatar;

  /// Jetons OAuth (YouTube) ou session et profil (TikTok), en JSON.
  final String? auth;
  final DateTime? syncedAt;

  /// Nom affiché (pseudo choisi sur TikTok), sinon le nom du compte.
  String get displayName {
    if (auth == null) return name;
    try {
      final nick = (jsonDecode(auth!) as Map)['nickname'];
      return nick is String && nick.trim().isNotEmpty ? nick.trim() : name;
    } catch (_) {
      return name;
    }
  }
}

class ListeningStats {
  ListeningStats({
    required this.totalListened,
    required this.playCount,
    required this.topTracks,
    required this.topArtists,
    required this.byDay,
  });
  final Duration totalListened;
  final int playCount;
  final List<(Track, int)> topTracks;
  final List<(String, int)> topArtists;

  /// Minutes écoutées sur les 7 derniers jours (index 0 = il y a 6 jours).
  final List<int> byDay;
}
