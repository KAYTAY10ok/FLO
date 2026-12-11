/// Lecture des données TikTok affichées par le site (connexion dans l'app).
///
/// FLŌ ouvre le vrai site TikTok, connecté avec le compte de l'utilisateur,
/// dans une vue web cachée, et lit ce que la page charge elle-même : profil
/// et sons favoris (nom, image, lien audio). Rien n'est signé ni imité.
library;

import 'dart:convert';

/// Un son TikTok (pas une vidéo).
class TikTokSound {
  const TikTokSound({
    required this.id,
    required this.title,
    this.author = '',
    this.album = '',
    this.duration = Duration.zero,
    this.playUrl,
    this.cover,
    this.original = false,
  });

  final String id;
  final String title;

  /// Personne (ou artiste) qui a mis le son sur TikTok.
  final String author;
  final String album;
  final Duration duration;

  /// Lien audio direct (MP3/M4A sur le CDN TikTok).
  final String? playUrl;

  /// Image du son : photo de profil de l'auteur ou pochette.
  final String? cover;

  /// Son original (créé par l'utilisateur) plutôt qu'une musique du catalogue.
  final bool original;

  String get pageUrl => 'https://www.tiktok.com/music/${_slug(title)}-$id';

  /// Taille estimée en téléchargement (≈ 128 kbit/s, 1 Mo si durée inconnue).
  int get estimatedBytes => duration > Duration.zero ? duration.inSeconds * 16000 + 32000 : 1024 * 1024;

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'album': album,
        'duration': duration.inSeconds,
        'playUrl': playUrl,
        'cover': cover,
        'original': original,
      };

  static String _slug(String s) {
    final out = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return out.isEmpty ? 'son' : out;
  }
}

/// Profil du compte connecté.
class TikTokProfile {
  const TikTokProfile({required this.uniqueId, this.nickname = '', this.avatar, this.secUid});
  final String uniqueId;
  final String nickname;
  final String? avatar;
  final String? secUid;

  String get displayName => nickname.isNotEmpty ? nickname : '@$uniqueId';
  String get profileUrl => 'https://www.tiktok.com/@$uniqueId';
}

/// JSON intégré aux pages TikTok (`__UNIVERSAL_DATA_FOR_REHYDRATION__` ou `SIGI_STATE`).
Object? universalData(String html) {
  for (final id in ['__UNIVERSAL_DATA_FOR_REHYDRATION__', 'SIGI_STATE', '__NEXT_DATA__']) {
    final m = RegExp('<script[^>]*id="$id"[^>]*>([\\s\\S]*?)</script>').firstMatch(html);
    if (m == null) continue;
    try {
      return jsonDecode(m.group(1)!);
    } catch (_) {}
  }
  return null;
}

/// Profil de l'utilisateur connecté, depuis les données d'une page TikTok.
TikTokProfile? parseProfile(Object? data) {
  TikTokProfile? found;
  void visit(Object? node, int depth) {
    if (found != null || depth > 12) return;
    if (node is Map) {
      // webapp.app-context → user (utilisateur connecté).
      final ctx = node['webapp.app-context'];
      if (ctx is Map && ctx['user'] is Map) {
        final u = ctx['user'] as Map;
        final id = _str(u['uniqueId']);
        if (id != null && id.isNotEmpty) {
          found = TikTokProfile(
            uniqueId: id,
            nickname: _str(u['nickName']) ?? _str(u['nickname']) ?? '',
            avatar: _url(u['avatarUri']) ?? _url(u['avatarThumb']) ?? _url(u['avatarMedium']),
            secUid: _str(u['secUid']),
          );
          return;
        }
      }
      for (final v in node.values) {
        visit(v, depth + 1);
      }
    } else if (node is List) {
      for (final v in node) {
        visit(v, depth + 1);
      }
    }
  }

  visit(data, 0);
  return found;
}

/// Profil public d'une page `tiktok.com/@pseudo` (photo grand format, nom affiché).
TikTokProfile? parsePublicProfile(Object? data) {
  if (data is! Map) return null;
  final scope = data['__DEFAULT_SCOPE__'] is Map ? data['__DEFAULT_SCOPE__'] as Map : data;
  final detail = scope['webapp.user-detail'];
  if (detail is! Map || detail['userInfo'] is! Map) return null;
  final u = (detail['userInfo'] as Map)['user'];
  if (u is! Map) return null;
  final id = _str(u['uniqueId']);
  if (id == null || id.isEmpty) return null;
  return TikTokProfile(
    uniqueId: id,
    nickname: _str(u['nickname']) ?? _str(u['nickName']) ?? '',
    avatar: _url(u['avatarLarger']) ?? _url(u['avatarMedium']) ?? _url(u['avatarThumb']),
    secUid: _str(u['secUid']),
  );
}

/// Où en est l'export des données demandé à TikTok.
enum DataExportState { requested, pending, needsUser, unsupported, failed }

/// Tous les sons trouvés dans une réponse TikTok (liste de favoris, page de
/// son…), dans l'ordre, sans doublon. Accepte les formats web et mobile.
///
/// Avec [skipVideos], les sons des vidéos (favoris vidéo, fil) sont ignorés :
/// seuls les sons listés pour eux-mêmes (Favoris › Sons, page d'un son) restent.
List<TikTokSound> extractSounds(Object? data, {bool skipVideos = false}) {
  final out = <String, TikTokSound>{};
  void visit(Object? node, int depth) {
    if (depth > 20) return;
    if (node is Map) {
      final s = _soundOf(node);
      if (s != null) {
        final prev = out[s.id];
        // Garde la version la plus complète (lien audio, image).
        if (prev == null || (prev.playUrl == null && s.playUrl != null) || (prev.cover == null && s.cover != null)) {
          out[s.id] = s;
        }
        return;
      }
      if (skipVideos && node['video'] is Map) return;
      for (final v in node.values) {
        visit(v, depth + 1);
      }
    } else if (node is List) {
      for (final v in node) {
        visit(v, depth + 1);
      }
    }
  }

  visit(data, 0);
  return out.values.toList();
}

/// Son sans lien audio ni image (page de vidéo dont la musique est masquée).
TikTokSound? _bareSound(Map node) {
  final id = _str(node['id']) ?? _str(node['idStr']);
  final title = _str(node['title']);
  if (id == null || title == null) return null;
  return TikTokSound(id: id, title: title.trim().isEmpty ? 'Son original' : title.trim(), author: (_str(node['authorName']) ?? '').trim());
}

TikTokSound? _soundOf(Map node) {
  final play = _url(node['playUrl']) ?? _url(node['play_url']);
  final title = _str(node['title']);
  final id = _str(node['id']) ?? _str(node['idStr']) ?? _str(node['id_str']) ?? _str(node['mid']);
  if (title == null || id == null || id.isEmpty) return null;
  // Un son a un lien audio ou, au moins, un auteur et une image de son.
  final cover = _url(node['coverLarge']) ??
      _url(node['coverMedium']) ??
      _url(node['coverThumb']) ??
      _url(node['cover_large']) ??
      _url(node['cover_medium']) ??
      _url(node['cover_thumb']) ??
      _url(node['cover_hd']);
  if (play == null && cover == null) return null;
  final author = _str(node['authorName']) ?? _str(node['author']) ?? _str(node['owner_nickname']) ?? _str(node['author_name']) ?? '';
  final seconds = _num(node['duration']) ?? _num(node['shoot_duration']) ?? _num(node['preciseDuration']) ?? 0;
  return TikTokSound(
    id: id,
    title: title.trim().isEmpty ? 'Son original' : title.trim(),
    author: author.trim(),
    album: (_str(node['album']) ?? '').trim(),
    duration: Duration(milliseconds: (seconds * 1000).round()),
    playUrl: play,
    cover: cover,
    original: node['original'] == true || node['is_original'] == true || node['is_original_sound'] == true,
  );
}

String? _str(Object? v) => switch (v) {
      final String s => s,
      final int i => '$i',
      _ => null,
    };

num? _num(Object? v) => switch (v) {
      final num n => n,
      final String s => num.tryParse(s),
      _ => null,
    };

/// Lien : chaîne, ou objet `{url_list: [...]}` / `{UrlList: [...]}` (formats mobiles).
String? _url(Object? v) {
  if (v is String) return v.startsWith('http') ? v : null;
  if (v is Map) {
    for (final k in ['url_list', 'UrlList', 'urlList']) {
      final l = v[k];
      if (l is List && l.isNotEmpty && l.first is String) return l.first as String;
    }
    final u = v['uri'] ?? v['url'];
    if (u is String && u.startsWith('http')) return u;
  }
  if (v is List && v.isNotEmpty) return _url(v.first);
  return null;
}

/// Identifiant d'un son dans un lien `tiktok.com/music/nom-123456`.
/// Accepte aussi les liens de partage `tiktokv.com/share/music/123.html`
/// et ceux de l'export TikTok `m.tiktok.com/h5/share/music/123.html`.
String? soundIdFromUrl(String url) =>
    RegExp(r'tiktokv?\.com/(?:[^?#\s]*/)?music/[^/?#\s]*?-?(\d{6,})').firstMatch(url)?.group(1);

/// Erreur de synchronisation TikTok (session expirée, page introuvable…).
class TikTokException implements Exception {
  TikTokException(this.message, {this.sessionExpired = false, this.noSoundsTab = false});
  final String message;
  final bool sessionExpired;

  /// Le site TikTok n'affiche pas Favoris › Sons (version ordinateur et mobile) :
  /// il reste l'export des données TikTok.
  final bool noSoundsTab;
  @override
  String toString() => message;
}

/// Accès au site TikTok avec la session du compte (vue web cachée).
/// La session est la liste des cookies TikTok du compte, en JSON.
abstract class TikTokBridge {
  /// Profil du compte connecté avec cette session.
  Future<TikTokProfile> profile(String session);

  /// Sons favoris (Favoris › Sons), du plus récent au plus ancien.
  Future<List<TikTokSound>> favoriteSounds(String session, TikTokProfile who, {int? max, void Function(int count)? progress});

  /// Son d'une page `tiktok.com/music/…` (ou d'un lien de vidéo).
  /// [urgent] : demandé par l'utilisateur (partage, lien collé), passe
  /// devant les tâches de fond.
  Future<TikTokSound?> soundFromLink(String session, String url, {bool urgent = false});

  /// En-têtes à joindre pour télécharger [url] (cookies TikTok du navigateur).
  Future<Map<String, String>> requestHeaders(String url) async => const {};

  /// Télécharge [url] depuis une page TikTok ouverte (dernier recours) ; null si impossible.
  Future<List<int>?> fetchInPage(String session, String url) async => null;

  /// Profil public (photo, nom affiché) d'un compte.
  Future<TikTokProfile?> publicProfile(String session, String uniqueId) async => null;

  /// Demande à TikTok l'export des données (JSON), comme depuis la page
  /// « Télécharger tes données ».
  Future<DataExportState> requestDataExport(String session) async => DataExportState.unsupported;

  /// Récupère l'export s'il est prêt : chemin du fichier dans [destDir], ou
  /// null s'il n'est pas encore prêt. [DataExportState.needsUser] si TikTok
  /// demande une vérification (mot de passe) : à faire dans la page visible.
  Future<(String?, DataExportState?)> downloadDataExport(String session, String destDir) async => (null, DataExportState.unsupported);

  /// Détails de plusieurs sons (nom, auteur, image, audio) d'après leurs
  /// identifiants ; [found] est appelé pour chaque son lu. Par défaut, une
  /// page par son ; la vue web en lit plusieurs par page.
  Future<void> soundsByIds(String session, List<String> ids, void Function(TikTokSound sound) found) async {
    for (final id in ids) {
      final s = await soundFromLink(session, 'https://www.tiktok.com/music/son-$id');
      if (s != null) found(s.id == id ? s : TikTokSound(id: id, title: s.title, author: s.author, album: s.album, duration: s.duration, playUrl: s.playUrl, cover: s.cover, original: s.original));
    }
  }
}

/// Vrai si la liste de cookies contient une session TikTok connectée.
bool hasTikTokSession(List<Map<String, Object?>> cookies) =>
    cookies.any((c) => (c['name'] == 'sessionid' || c['name'] == 'sessionid_ss') && '${c['value'] ?? ''}'.isNotEmpty);

/// Date d'expiration d'un cookie en millisecondes (null = cookie de session).
/// WebView2 la donne en secondes (−1 pour une session), WebKit en millisecondes.
int? cookieExpiryMs(Object? raw) {
  if (raw is! num || raw <= 0) return null;
  return raw < 100000000000 ? (raw * 1000).round() : raw.round();
}

/// Pseudo dans un lien de profil `tiktok.com/@pseudo` (ou `/@pseudo`).
String? profileIdFromUrl(String url) {
  final m = RegExp(r'(?:tiktok\.com)?/@([A-Za-z0-9._-]+)').firstMatch(url);
  return m == null ? null : Uri.decodeComponent(m.group(1)!);
}

/// Compte connecté d'après `passport/web/account/info` (réponse JSON du site).
TikTokProfile? parsePassportAccount(Object? json) {
  if (json is! Map) return null;
  final d = json['data'];
  if (d is! Map) return null;
  final id = _str(d['username']) ?? _str(d['unique_id']);
  if (id == null || id.isEmpty) return null;
  return TikTokProfile(
    uniqueId: id,
    nickname: _str(d['screen_name']) ?? _str(d['nickname']) ?? '',
    avatar: _url(d['avatar_url']) ?? _url(d['avatar_larger']) ?? _url(d['avatar_thumb']),
    secUid: _str(d['sec_user_id']),
  );
}

/// Le son d'une page TikTok : page d'une vidéo (son de la vidéo) ou page
/// d'un son. Les autres sons de la page (suggestions) sont ignorés.
TikTokSound? soundOfPage(Object? data, {String? url}) {
  if (data is Map) {
    final scope = data['__DEFAULT_SCOPE__'] is Map ? data['__DEFAULT_SCOPE__'] as Map : data;
    // Vidéo : webapp.video-detail › itemInfo › itemStruct › music.
    final video = scope['webapp.video-detail'];
    if (video is Map) {
      final item = (video['itemInfo'] is Map ? video['itemInfo']['itemStruct'] : null);
      if (item is Map && item['music'] is Map) {
        final s = extractSounds(item['music']).firstOrNull ?? _bareSound(item['music'] as Map);
        if (s != null) {
          // Lien de musique absent (fréquent pour les titres du catalogue) :
          // le son de la vidéo elle-même (MP4) sert de source audio.
          if (s.playUrl == null && item['video'] is Map) {
            final v = item['video'] as Map;
            final alt = _url(v['playAddr']) ?? _url(v['downloadAddr']) ?? _url(v['play_addr']) ?? _url(v['download_addr']);
            if (alt != null) {
              return TikTokSound(
                id: s.id,
                title: s.title,
                author: s.author,
                album: s.album,
                duration: s.duration > Duration.zero ? s.duration : Duration(seconds: (_num(v['duration']) ?? 0).round()),
                playUrl: alt,
                cover: s.cover ?? _url(v['cover']),
                original: s.original,
              );
            }
          }
          return s;
        }
      }
    }
    // Son : webapp.music-detail › musicInfo › music.
    final music = scope['webapp.music-detail'];
    if (music is Map && music['musicInfo'] is Map) {
      final s = extractSounds((music['musicInfo'] as Map)['music']).firstOrNull;
      if (s != null) return s;
    }
  }
  final all = extractSounds(data);
  final id = url == null ? null : soundIdFromUrl(url);
  return all.where((s) => s.id == id).firstOrNull ?? (id == null ? null : all.firstOrNull);
}
