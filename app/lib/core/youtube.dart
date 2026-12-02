import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'smart_import.dart';

/// Requête HTTP minimale (injectable pour les tests) : (code, corps).
typedef HttpSend = Future<(int, String)> Function(String method, Uri uri, {Map<String, String>? headers, Map<String, String>? form});

Future<(int, String)> defaultHttpSend(String method, Uri uri, {Map<String, String>? headers, Map<String, String>? form}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.openUrl(method, uri);
    headers?.forEach(req.headers.set);
    if (form != null) {
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      req.write(Uri(queryParameters: form).query);
    }
    final res = await req.close().timeout(const Duration(seconds: 20));
    return (res.statusCode, await res.transform(utf8.decoder).join());
  } finally {
    client.close(force: true);
  }
}

class YouTubeAuthException implements Exception {
  YouTubeAuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Jetons OAuth Google (stockés uniquement sur l'appareil).
class YouTubeTokens {
  const YouTubeTokens({required this.accessToken, this.refreshToken, required this.expiresAt});
  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAt;

  bool get expired => DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 1)));

  String encode() => jsonEncode({'access': accessToken, 'refresh': refreshToken, 'expires': expiresAt.millisecondsSinceEpoch});
  static YouTubeTokens decode(String s) {
    final m = jsonDecode(s) as Map<String, dynamic>;
    return YouTubeTokens(
      accessToken: m['access'] as String,
      refreshToken: m['refresh'] as String?,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(m['expires'] as int),
    );
  }
}

/// Configuration OAuth : identifiant client Google de l'app (créé gratuitement
/// dans Google Cloud Console). Le « secret » d'un client de bureau n'est pas
/// confidentiel selon Google, il sert seulement à l'échange du code.
class GoogleOAuthConfig {
  const GoogleOAuthConfig({required this.clientId, this.clientSecret, required this.redirectUri});
  final String clientId;
  final String? clientSecret;
  final String redirectUri;

  /// Schéma de redirection iOS : `com.googleusercontent.apps.XXXX`.
  static String reversedClientId(String clientId) =>
      clientId.endsWith('.apps.googleusercontent.com') ? 'com.googleusercontent.apps.${clientId.replaceAll('.apps.googleusercontent.com', '')}' : clientId;
}

/// PKCE : vérificateur aléatoire et défi SHA-256 (RFC 7636).
(String, String) pkcePair({Random? random}) {
  final r = random ?? Random.secure();
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final verifier = List.generate(64, (_) => chars[r.nextInt(chars.length)]).join();
  final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
  return (verifier, challenge);
}

/// Client de l'API YouTube Data v3 (lecture seule).
class YouTubeClient {
  YouTubeClient(this.config, {HttpSend? http}) : _http = http ?? defaultHttpSend;

  final GoogleOAuthConfig config;
  final HttpSend _http;
  static const scope = 'https://www.googleapis.com/auth/youtube.readonly';

  Uri authorizationUrl({required String challenge, required String state}) => Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': config.clientId,
        'redirect_uri': config.redirectUri,
        'response_type': 'code',
        'scope': scope,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'access_type': 'offline',
        'prompt': 'consent select_account',
        'state': state,
      });

  Future<YouTubeTokens> _token(Map<String, String> form, {String? keepRefresh}) async {
    final (code, body) = await _http('POST', Uri.https('oauth2.googleapis.com', '/token'), form: {
      'client_id': config.clientId,
      if (config.clientSecret != null && config.clientSecret!.isNotEmpty) 'client_secret': config.clientSecret!,
      ...form,
    });
    final json = jsonDecode(body) as Map<String, dynamic>;
    if (code != 200) throw YouTubeAuthException((json['error_description'] ?? json['error'] ?? 'HTTP $code').toString());
    return YouTubeTokens(
      accessToken: json['access_token'] as String,
      refreshToken: (json['refresh_token'] as String?) ?? keepRefresh,
      expiresAt: DateTime.now().add(Duration(seconds: (json['expires_in'] as num?)?.toInt() ?? 3600)),
    );
  }

  Future<YouTubeTokens> exchangeCode(String code, String verifier) =>
      _token({'code': code, 'code_verifier': verifier, 'grant_type': 'authorization_code', 'redirect_uri': config.redirectUri});

  Future<YouTubeTokens> refresh(YouTubeTokens t) {
    if (t.refreshToken == null) throw YouTubeAuthException('Session expirée : reconnecte le compte.');
    return _token({'refresh_token': t.refreshToken!, 'grant_type': 'refresh_token'}, keepRefresh: t.refreshToken);
  }

  Future<Map<String, dynamic>> _get(YouTubeTokens t, String path, Map<String, String> query) async {
    final (code, body) = await _http('GET', Uri.https('www.googleapis.com', '/youtube/v3/$path', query), headers: {
      'Authorization': 'Bearer ${t.accessToken}',
      'Accept': 'application/json',
    });
    final json = jsonDecode(body) as Map<String, dynamic>;
    if (code == 401) throw YouTubeAuthException('Session expirée : reconnecte le compte.');
    if (code != 200) {
      final err = json['error'];
      throw YouTubeAuthException(err is Map ? (err['message'] ?? 'HTTP $code').toString() : 'HTTP $code');
    }
    return json;
  }

  /// Nom et avatar de la chaîne du compte connecté.
  Future<(String, String?)> profile(YouTubeTokens t) async {
    final json = await _get(t, 'channels', {'part': 'snippet', 'mine': 'true'});
    final items = (json['items'] as List?) ?? const [];
    if (items.isEmpty) return ('YouTube', null);
    final snippet = (items.first as Map)['snippet'] as Map;
    return (snippet['title'] as String? ?? 'YouTube', _thumb(snippet['thumbnails']));
  }

  /// Vidéos aimées, de la plus récente à la plus ancienne (jusqu'à [max]).
  Future<List<FindEntry>> likedVideos(YouTubeTokens t, {int max = 200, int? accountId}) async {
    final out = <FindEntry>[];
    String? page;
    do {
      final json = await _get(t, 'videos', {
        'myRating': 'like',
        'part': 'snippet,contentDetails',
        'maxResults': '${min(50, max - out.length)}',
        'pageToken': ?page,
      });
      for (final item in (json['items'] as List?) ?? const []) {
        final m = item as Map;
        final snippet = m['snippet'] as Map;
        final rawTitle = snippet['title'] as String? ?? '';
        final channel = (snippet['channelTitle'] as String? ?? '').replaceAll(RegExp(r'\s*-\s*Topic$'), '');
        // « Artiste - Titre » si possible ; sinon titre + chaîne (chaînes « Artiste - Topic » de YouTube Music).
        final cleaned = rawTitle.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*(official|clip|video|audio|lyrics?|paroles|visuali[sz]er)[^\)\]]*[\)\]]', caseSensitive: false), '').trim();
        final title = cleaned.contains(' - ') ? cleaned : (channel.isEmpty ? cleaned : '$cleaned — $channel');
        out.add(FindEntry(
          url: 'https://www.youtube.com/watch?v=${m['id']}',
          kind: FindKind.like,
          title: title,
          author: channel,
          thumbnail: _thumb(snippet['thumbnails']),
          accountId: accountId,
          date: DateTime.now().subtract(Duration(seconds: out.length)), // garde l'ordre « aimé récemment »
        ));
      }
      page = json['nextPageToken'] as String?;
    } while (page != null && out.length < max);
    return out;
  }

  static String? _thumb(Object? thumbnails) {
    if (thumbnails is! Map) return null;
    for (final k in const ['medium', 'high', 'default']) {
      final t = thumbnails[k];
      if (t is Map && t['url'] is String) return t['url'] as String;
    }
    return null;
  }
}
