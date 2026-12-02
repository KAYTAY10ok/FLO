import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'smart_import.dart';

/// Aperçu public d'un lien (service oEmbed officiel de TikTok ou YouTube) :
/// légende, auteur. N'est appelé que sur demande de l'utilisateur.
class LinkPreview {
  const LinkPreview({this.caption, this.author, this.thumbnail});
  final String? caption;
  final String? author;
  final String? thumbnail;
}

/// Requête GET : retourne (code HTTP, corps, adresse de redirection éventuelle).
typedef HttpGet = Future<(int, String, String?)> Function(Uri uri);

Future<(int, String, String?)> _defaultGet(Uri uri) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..userAgent = 'FLO/1.0';
  try {
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 10));
    return (res.statusCode, body, res.headers.value(HttpHeaders.locationHeader));
  } finally {
    client.close(force: true);
  }
}

/// Résout les liens courts (vm.tiktok.com, youtu.be…) vers l'adresse complète.
Future<String> resolveShortLink(String url, {HttpGet? get}) async {
  final fetch = get ?? _defaultGet;
  var current = url;
  for (var i = 0; i < 5; i++) {
    final uri = Uri.tryParse(current);
    if (uri == null) break;
    final short = const ['vm.tiktok.com', 'vt.tiktok.com'].contains(uri.host);
    if (!short) break;
    final (code, _, location) = await fetch(uri);
    if (code < 300 || code >= 400 || location == null) break;
    current = uri.resolve(location).toString();
  }
  return current;
}

/// Légende et auteur d'une vidéo TikTok ou YouTube. Null si indisponible
/// (vidéo privée ou supprimée, pas de réseau, plateforme non prise en charge).
Future<LinkPreview?> fetchLinkPreview(String url, {HttpGet? get}) async {
  final fetch = get ?? _defaultGet;
  final platform = detectPlatform(url);
  Uri endpoint;
  try {
    switch (platform) {
      case SocialPlatform.tiktok:
        final full = await resolveShortLink(url, get: fetch);
        endpoint = Uri.https('www.tiktok.com', '/oembed', {'url': full});
      case SocialPlatform.youtube:
        endpoint = Uri.https('www.youtube.com', '/oembed', {'url': url, 'format': 'json'});
      default:
        return null;
    }
    final (code, body, _) = await fetch(endpoint);
    if (code != 200) return null;
    final json = jsonDecode(body);
    if (json is! Map) return null;
    String? clean(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    return LinkPreview(caption: clean(json['title']), author: clean(json['author_name']), thumbnail: clean(json['thumbnail_url']));
  } on TimeoutException {
    return null;
  } on SocketException {
    return null;
  } on FormatException {
    return null;
  } on HttpException {
    return null;
  }
}

/// Titre de morceau probable dans une légende : YouTube « Artiste - Titre (Clip) »
/// est fiable ; une légende TikTok ne l'est pas (on la garde pour la recherche).
String? songTitleFromPreview(SocialPlatform platform, LinkPreview p) {
  if (platform != SocialPlatform.youtube || p.caption == null) return null;
  final t = p.caption!.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*(official|clip|video|audio|lyrics?|paroles|visuali[sz]er)[^\)\]]*[\)\]]', caseSensitive: false), '').trim();
  return t.contains(' - ') || t.contains(' — ') ? t : null;
}
