import 'dart:convert';
import 'dart:math';

import 'models.dart';

enum SmartSort { title, artist, added, plays, lastPlayed, duration, random }

/// Règles d'une liste intelligente créée par l'utilisateur.
/// Tous les critères renseignés doivent être vrais (ET logique).
class SmartRules {
  const SmartRules({
    this.genre,
    this.artist,
    this.favoritesOnly = false,
    this.minPlays,
    this.maxPlays,
    this.addedWithinDays,
    this.notPlayedForDays,
    this.minMinutes,
    this.maxMinutes,
    this.sort = SmartSort.added,
    this.limit,
  });

  /// Genre exact (insensible à la casse).
  final String? genre;

  /// Artiste : contient ce texte (insensible à la casse).
  final String? artist;
  final bool favoritesOnly;
  final int? minPlays;
  final int? maxPlays;
  final int? addedWithinDays;

  /// Jamais écouté, ou pas depuis N jours.
  final int? notPlayedForDays;
  final int? minMinutes;
  final int? maxMinutes;
  final SmartSort sort;
  final int? limit;

  bool get isEmpty =>
      genre == null &&
      artist == null &&
      !favoritesOnly &&
      minPlays == null &&
      maxPlays == null &&
      addedWithinDays == null &&
      notPlayedForDays == null &&
      minMinutes == null &&
      maxMinutes == null;

  bool matches(Track t, DateTime now) {
    if (genre != null && t.genre.toLowerCase() != genre!.toLowerCase()) return false;
    if (artist != null && !t.displayArtist.toLowerCase().contains(artist!.toLowerCase())) return false;
    if (favoritesOnly && !t.favorite) return false;
    if (minPlays != null && t.playCount < minPlays!) return false;
    if (maxPlays != null && t.playCount > maxPlays!) return false;
    if (addedWithinDays != null && t.addedAt.isBefore(now.subtract(Duration(days: addedWithinDays!)))) return false;
    if (notPlayedForDays != null && t.lastPlayedAt != null && t.lastPlayedAt!.isAfter(now.subtract(Duration(days: notPlayedForDays!)))) {
      return false;
    }
    final minutes = t.durationMs / 60000;
    if (minMinutes != null && minutes < minMinutes!) return false;
    if (maxMinutes != null && minutes > maxMinutes!) return false;
    return true;
  }

  List<Track> apply(Iterable<Track> tracks, {DateTime? now, Random? random}) {
    final at = now ?? DateTime.now();
    final list = tracks.where((t) => matches(t, at)).toList();
    int byText(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    switch (sort) {
      case SmartSort.title:
        list.sort((a, b) => byText(a.title, b.title));
      case SmartSort.artist:
        list.sort((a, b) {
          final c = byText(a.displayArtist, b.displayArtist);
          return c != 0 ? c : byText(a.title, b.title);
        });
      case SmartSort.added:
        list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      case SmartSort.plays:
        list.sort((a, b) => b.playCount.compareTo(a.playCount));
      case SmartSort.lastPlayed:
        list.sort((a, b) => (b.lastPlayedAt ?? DateTime(0)).compareTo(a.lastPlayedAt ?? DateTime(0)));
      case SmartSort.duration:
        list.sort((a, b) => a.durationMs.compareTo(b.durationMs));
      case SmartSort.random:
        list.shuffle(random ?? Random());
    }
    return limit == null ? list : list.take(limit!).toList();
  }

  Map<String, Object?> toJson() => {
        'genre': genre,
        'artist': artist,
        'favoritesOnly': favoritesOnly,
        'minPlays': minPlays,
        'maxPlays': maxPlays,
        'addedWithinDays': addedWithinDays,
        'notPlayedForDays': notPlayedForDays,
        'minMinutes': minMinutes,
        'maxMinutes': maxMinutes,
        'sort': sort.name,
        'limit': limit,
      }..removeWhere((_, v) => v == null || v == false);

  factory SmartRules.fromJson(Map<String, dynamic> j) => SmartRules(
        genre: j['genre'] as String?,
        artist: j['artist'] as String?,
        favoritesOnly: j['favoritesOnly'] as bool? ?? false,
        minPlays: j['minPlays'] as int?,
        maxPlays: j['maxPlays'] as int?,
        addedWithinDays: j['addedWithinDays'] as int?,
        notPlayedForDays: j['notPlayedForDays'] as int?,
        minMinutes: j['minMinutes'] as int?,
        maxMinutes: j['maxMinutes'] as int?,
        sort: SmartSort.values.firstWhere((s) => s.name == j['sort'], orElse: () => SmartSort.added),
        limit: j['limit'] as int?,
      );

  String encode() => jsonEncode(toJson());
  static SmartRules decode(String s) => SmartRules.fromJson(jsonDecode(s) as Map<String, dynamic>);
}

class SmartPlaylist {
  const SmartPlaylist({required this.id, required this.name, required this.rules});
  final int id;
  final String name;
  final SmartRules rules;
}
