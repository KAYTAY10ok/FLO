import 'dart:convert';

import 'duplicates.dart';
import 'models.dart';

/// Smart Import : liens et exports de données des réseaux sociaux.
///
/// FLŌ ne télécharge jamais l'audio depuis TikTok, Instagram ou YouTube
/// (interdit par leurs conditions). Il garde le lien (« À trouver »), et
/// importe seulement les fichiers que l'utilisateur a enregistrés lui-même
/// avec la fonction officielle de l'app.
enum SocialPlatform { tiktok, instagram, youtube, soundcloud, spotify, appleMusic, other }

/// Nature d'une entrée d'export : vidéo aimée, favori, son favori, partage.
enum FindKind { like, favorite, sound, saved, shared }

SocialPlatform detectPlatform(String url) {
  final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  bool on(String d) => host == d || host.endsWith('.$d');
  if (on('tiktok.com') || on('tiktokv.com')) return SocialPlatform.tiktok;
  if (on('instagram.com') || on('instagr.am')) return SocialPlatform.instagram;
  if (on('youtube.com') || on('youtu.be')) return SocialPlatform.youtube;
  if (on('soundcloud.com')) return SocialPlatform.soundcloud;
  if (on('spotify.com') || on('spotify.link')) return SocialPlatform.spotify;
  if (on('music.apple.com')) return SocialPlatform.appleMusic;
  return SocialPlatform.other;
}

final _urlPattern = RegExp(r'''https?://[^\s"'<>]+''', caseSensitive: false);

/// Toutes les adresses web d'un texte (lien copié, message partagé…).
List<String> extractUrls(String text) => _urlPattern
    .allMatches(text)
    .map((m) => m.group(0)!.replaceAll(RegExp(r'[).,;!?]+$'), ''))
    .toSet()
    .toList();

class FindEntry {
  const FindEntry({required this.url, required this.kind, this.date, this.title, this.thumbnail, this.author, this.accountId});
  final String url;
  final FindKind kind;
  final DateTime? date;
  final String? title;
  final String? thumbnail;
  final String? author;
  final int? accountId;
  SocialPlatform get platform => detectPlatform(url);
}

/// Lit un export de données TikTok ou Instagram (JSON ou TXT), ou n'importe
/// quel texte contenant des liens. Résultat dédoublonné, du plus récent au plus ancien.
List<FindEntry> parseDataExport(String content) {
  final out = <String, FindEntry>{};
  void add(FindEntry e) {
    final key = canonicalUrl(e.url);
    final prev = out[key];
    if (prev == null || (prev.date == null && e.date != null)) out[key] = e;
  }

  final trimmed = content.trimLeft().replaceFirst('﻿', '');
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      _walk(jsonDecode(trimmed), const [], add);
    } on FormatException {
      // Pas du JSON valide : on passe à la lecture texte.
    }
  }
  if (out.isEmpty) _parseText(content, add);
  final list = out.values.toList()
    ..sort((a, b) {
      if (a.date == null && b.date == null) return 0;
      if (a.date == null) return 1;
      if (b.date == null) return -1;
      return b.date!.compareTo(a.date!);
    });
  return list;
}

const _linkKeys = ['link', 'Link', 'href', 'url', 'Url', 'URL', 'VideoLink', 'uri'];
const _dateKeys = ['date', 'Date', 'timestamp', 'Timestamp', 'creation_timestamp', 'time'];

void _walk(Object? node, List<String> path, void Function(FindEntry) add) {
  if (node is Map) {
    String? link;
    for (final k in _linkKeys) {
      final v = node[k];
      if (v is String && v.startsWith('http')) {
        link = v;
        break;
      }
    }
    if (link != null) {
      Object? rawDate;
      for (final k in _dateKeys) {
        if (node[k] != null) {
          rawDate = node[k];
          break;
        }
      }
      final title = node['title'] ?? node['Title'] ?? node['value'];
      add(FindEntry(
        url: link,
        kind: _kindFromPath(path),
        date: _parseDate(rawDate),
        title: title is String && title.isNotEmpty && !title.startsWith('http') ? title : null,
      ));
    }
    for (final e in node.entries) {
      if (e.value is Map || e.value is List) _walk(e.value, [...path, '${e.key}'], add);
    }
  } else if (node is List) {
    for (final item in node) {
      _walk(item, path, add);
    }
  }
}

FindKind _kindFromPath(List<String> path) {
  final p = path.join('/').toLowerCase();
  if (p.contains('sound') || p.contains('music') || p.contains('audio')) return FindKind.sound;
  // TikTok range les vidéos aimées sous « Like List › ItemFavoriteList » :
  // « like » passe donc avant « favorite ».
  if (p.contains('like')) return FindKind.like;
  if (p.contains('favorite') || p.contains('favourite')) return FindKind.favorite;
  if (p.contains('saved') || p.contains('collection')) return FindKind.saved;
  return FindKind.shared;
}

DateTime? _parseDate(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    // Secondes (Instagram) ou millisecondes.
    final v = raw.toInt();
    return DateTime.fromMillisecondsSinceEpoch(v > 100000000000 ? v : v * 1000, isUtc: true);
  }
  if (raw is String) {
    final s = raw.trim();
    final asInt = int.tryParse(s);
    if (asInt != null) return _parseDate(asInt);
    return DateTime.tryParse(s.replaceFirst(' UTC', 'Z'));
  }
  return null;
}

/// Format texte des exports TikTok : « Date: … » puis « Link: … », par blocs,
/// sous des titres de section (« Favorite Videos », « Like List »…).
void _parseText(String content, void Function(FindEntry) add) {
  DateTime? pendingDate;
  var section = <String>[];
  for (final raw in const LineSplitter().convert(content)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final lower = line.toLowerCase();
    if (lower.startsWith('date:')) {
      pendingDate = _parseDate(line.substring(5).trim());
      continue;
    }
    final urls = extractUrls(line);
    if (urls.isEmpty) {
      if (!line.contains(':') && line.length < 60) section = [line];
      continue;
    }
    for (final u in urls) {
      add(FindEntry(url: u, kind: _kindFromPath(section), date: pendingDate));
    }
    pendingDate = null;
  }
}

/// Recherche du morceau dans Apple Music ou Spotify (ouverture de l'app officielle).
Uri appleMusicSearch(String term) => Uri.https('music.apple.com', '/search', {'term': term});
Uri spotifySearch(String term) => Uri.parse('https://open.spotify.com/search/${Uri.encodeComponent(term)}');

/// TikTok : titre du morceau lu dans un lien de son
/// (`tiktok.com/music/Blinding-Lights-6789…` → « Blinding Lights »).
/// Null pour les « sons originaux » (voix, montages), qui ne sont pas des morceaux.
String? tiktokSoundTitle(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || detectPlatform(url) != SocialPlatform.tiktok) return null;
  final i = uri.pathSegments.indexOf('music');
  if (i < 0 || i + 1 >= uri.pathSegments.length) return null;
  var slug = Uri.decodeComponent(uri.pathSegments[i + 1]);
  // Lien de partage (`share/music/123.html`) : pas de nom dans le lien.
  if (RegExp(r'^\d+(\.html)?$').hasMatch(slug)) return null;
  slug = slug.replaceFirst(RegExp(r'-\d{6,}$'), '');
  final lower = slug.toLowerCase();
  const generic = ['original-sound', 'son-original', 'sonido-original', 'originalton', 'suono-originale', 'som-original', 'original-audio'];
  if (slug.isEmpty || generic.any(lower.startsWith)) return null;
  return slug.replaceAll(RegExp(r'[-_]+'), ' ').trim();
}

/// Clé de dédoublonnage : un son TikTok par identifiant (plusieurs vidéos
/// favorites sur le même son = une seule entrée), sinon le lien sans paramètres.
String canonicalUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme) return url.trim();
  if (detectPlatform(url) == SocialPlatform.tiktok) {
    final i = uri.pathSegments.indexOf('music');
    if (i >= 0 && i + 1 < uri.pathSegments.length) {
      final id = RegExp(r'(\d{6,})$').firstMatch(uri.pathSegments[i + 1])?.group(1);
      if (id != null) return 'https://www.tiktok.com/music/$id';
    }
  }
  // Les paramètres de suivi (?is_from_webapp, utm…) ne changent pas le contenu,
  // sauf YouTube (?v=…).
  if (detectPlatform(url) == SocialPlatform.youtube && uri.queryParameters.containsKey('v')) {
    return 'https://www.youtube.com/watch?v=${uri.queryParameters['v']}';
  }
  return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}${uri.path}';
}

/// Retrouve, parmi [items], l'élément correspondant au titre noté
/// (« Titre — Artiste », « Artiste - Titre » ou « Titre »). Le type de version
/// doit être identique : un slowed, un bass boosted ou un remix n'est jamais
/// pris pour l'original. Null si aucun ou plusieurs éléments correspondent.
T? matchNoted<T>(String? noted, Iterable<T> items, String Function(T) titleOf, String Function(T) artistOf) {
  if (noted == null || noted.trim().isEmpty) return null;
  final parts = noted.split(RegExp(r'\s+[—–-]\s+')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  bool sameTitle(T t, String x) =>
      Duplicates.normalizeTitle(titleOf(t)) == Duplicates.normalizeTitle(x) && Duplicates.classify(titleOf(t)) == Duplicates.classify(x);
  bool sameArtist(T t, String x) => Duplicates.normalizeArtist(artistOf(t)) == Duplicates.normalizeArtist(x);
  Iterable<T> hits;
  if (parts.length >= 2) {
    final a = parts[0], b = parts.sublist(1).join(' - ');
    hits = items.where((t) => (sameTitle(t, a) && sameArtist(t, b)) || (sameTitle(t, b) && sameArtist(t, a)));
    // Lien de son TikTok sans séparateur clair : « Titre Artiste » est essayé en entier ensuite.
    if (hits.isEmpty) hits = items.where((t) => sameTitle(t, noted));
  } else {
    hits = items.where((t) => sameTitle(t, noted));
  }
  final list = hits.toList();
  return list.length == 1 ? list.single : null;
}

/// Associe un lien « À trouver » à un titre de la bibliothèque FLŌ.
Track? matchFindToTrack(String? noted, Iterable<Track> tracks) =>
    matchNoted<Track>(noted, tracks, (t) => t.title, (t) => t.displayArtist);
