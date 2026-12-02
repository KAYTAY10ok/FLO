import 'dart:convert';
import 'dart:io';

import 'package:flo/core/accounts_service.dart';
import 'package:flo/core/database.dart';
import 'package:flo/core/downloader.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/core/smart_import.dart';
import 'package:flo/core/youtube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Faux serveurs Google : jetons, chaîne, vidéos aimées (2 pages).
final requests = <(String, Uri, Map<String, String>?)>[];
Future<(int, String)> fakeGoogle(String method, Uri uri, {Map<String, String>? headers, Map<String, String>? form}) async {
  requests.add((method, uri, form));
  if (uri.host == 'oauth2.googleapis.com') {
    if (form!['grant_type'] == 'authorization_code' && form['code'] == 'bon-code') {
      return (200, jsonEncode({'access_token': 'A1', 'refresh_token': 'R1', 'expires_in': 3600}));
    }
    if (form['grant_type'] == 'refresh_token') return (200, jsonEncode({'access_token': 'A2', 'expires_in': 3600}));
    return (400, jsonEncode({'error': 'invalid_grant', 'error_description': 'Code invalide'}));
  }
  if (headers?['Authorization'] == 'Bearer EXPIRE') return (401, jsonEncode({'error': {'message': 'Invalid Credentials'}}));
  if (uri.path.endsWith('/channels')) {
    return (200, jsonEncode({'items': [{'snippet': {'title': 'Gab', 'thumbnails': {'default': {'url': 'https://yt3/avatar.jpg'}}}}]}));
  }
  if (uri.path.endsWith('/videos')) {
    final page2 = uri.queryParameters['pageToken'] == 'P2';
    return (200, jsonEncode({
      'items': page2
          ? [{'id': 'v3', 'snippet': {'title': 'Ambre', 'channelTitle': 'Sora - Topic', 'thumbnails': {'medium': {'url': 'https://i/3.jpg'}}}}]
          : [
              {'id': 'v1', 'snippet': {'title': 'Lune Rouge - Nuit Bleue (Official Video)', 'channelTitle': 'Lune Rouge', 'thumbnails': {'medium': {'url': 'https://i/1.jpg'}}}},
              {'id': 'v2', 'snippet': {'title': 'Été Indien (Slowed)', 'channelTitle': 'Lune Rouge', 'thumbnails': {'medium': {'url': 'https://i/2.jpg'}}}},
            ],
      if (!page2) 'nextPageToken': 'P2',
    }));
  }
  return (404, '{}');
}

YouTubeClient client() => YouTubeClient(const GoogleOAuthConfig(clientId: 'id.apps.googleusercontent.com', clientSecret: 's', redirectUri: 'http://127.0.0.1:5000'), http: fakeGoogle);

void main() {
  setUp(requests.clear);

  group('YouTube', () {
    test('PKCE et adresse de connexion', () {
      final (verifier, challenge) = pkcePair();
      expect(verifier.length, 64);
      expect(challenge, isNot(contains('=')));
      final url = client().authorizationUrl(challenge: challenge, state: 'xyz');
      expect(url.queryParameters['code_challenge_method'], 'S256');
      expect(url.queryParameters['scope'], YouTubeClient.scope);
      expect(url.queryParameters['access_type'], 'offline');
      expect(GoogleOAuthConfig.reversedClientId('123-abc.apps.googleusercontent.com'), 'com.googleusercontent.apps.123-abc');
    });

    test('code échangé, jetons rafraîchis (le refresh token est conservé)', () async {
      final t = await client().exchangeCode('bon-code', 'v');
      expect(t.accessToken, 'A1');
      expect(requests.single.$3!['code_verifier'], 'v');
      final r = await client().refresh(t);
      expect(r.accessToken, 'A2');
      expect(r.refreshToken, 'R1');
      expect(YouTubeTokens.decode(r.encode()).refreshToken, 'R1');
      expect(() => client().exchangeCode('mauvais', 'v'), throwsA(isA<YouTubeAuthException>()));
    });

    test('profil et vidéos aimées (pagination, titres nettoyés, miniatures)', () async {
      final t = YouTubeTokens(accessToken: 'A1', refreshToken: 'R1', expiresAt: DateTime.now().add(const Duration(hours: 1)));
      expect(await client().profile(t), ('Gab', 'https://yt3/avatar.jpg'));
      final liked = await client().likedVideos(t, accountId: 7);
      expect(liked.map((e) => e.title), ['Lune Rouge - Nuit Bleue', 'Été Indien (Slowed) — Lune Rouge', 'Ambre — Sora']);
      expect(liked.first.url, 'https://www.youtube.com/watch?v=v1');
      expect(liked.first.thumbnail, 'https://i/1.jpg');
      expect(liked.every((e) => e.accountId == 7), isTrue);
    });

    test('session expirée : erreur claire', () async {
      final t = YouTubeTokens(accessToken: 'EXPIRE', expiresAt: DateTime.now().add(const Duration(hours: 1)));
      expect(() => client().profile(t), throwsA(isA<YouTubeAuthException>()));
    });
  });

  group('Comptes et téléchargements', () {
    late Directory root;
    late Library library;
    late Settings settings;
    final calls = <List<String>>[];

    /// Faux yt-dlp : -j renvoie les infos ; sinon « télécharge » un fichier.
    Future<(int, String, String)> fakeYtDlp(String exe, List<String> args) async {
      calls.add(args);
      final url = args.last;
      if (url.contains('supprimee')) return (1, '', 'ERROR: [youtube] xyz: Video unavailable');
      if (args.contains('-j')) {
        return (0, jsonEncode({'title': 'Nuit Bleue', 'artist': 'Lune Rouge', 'filesize': url.contains('enorme') ? 20 * 1073741824 : 4000000, 'duration': 200}), '');
      }
      final dir = File(args[args.indexOf('-o') + 1]).parent.path;
      final id = Uri.parse(url).queryParameters['v'] ?? 'x';
      final ytId = '${id}AbCdEfGhIjK'.substring(0, 11); // identifiant YouTube réaliste (11 caractères)
      final f = File('$dir/Lune Rouge - Nuit Bleue $id [$ytId].m4a')..writeAsStringSync('audio');
      File('$dir/Lune Rouge - Nuit Bleue $id [$ytId].webp').writeAsBytesSync([1, 2, 3]);
      return (0, '${f.path}\n', '');
    }

    setUp(() async {
      calls.clear();
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      root = Directory.systemTemp.createTempSync('flo_accounts');
      library = Library(FloDatabase.inMemory(), FloPaths.forTest(root), settings);
      Directory('${root.path}/tools').createSync();
      File('${root.path}/tools/${Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp'}').writeAsStringSync('fake');
    });
    tearDown(() => root.deleteSync(recursive: true));

    AccountsService service() => AccountsService(
          library: library,
          settings: settings,
          downloader: AudioDownloader(toolsDir: '${root.path}/tools', run: fakeYtDlp),
          signIn: () async => (client(), await client().exchangeCode('bon-code', 'v')),
          youtubeClient: client,
          previewGet: (uri) async => (404, '', null),
        );

    test('connexion YouTube : compte créé, favoris proposés avec nom et image', () async {
      final s = service();
      final a = await s.connectYouTube();
      expect(a.name, 'Gab');
      expect(a.avatar, 'https://yt3/avatar.jpg');
      final sug = s.suggestions(accountId: a.id);
      expect(sug.length, 3);
      expect(sug.first.thumbnail, isNotNull);
      expect(s.favoritesOf(a), 3);
    });

    test('compte TikTok depuis l\'export : N favoris les plus récents', () async {
      final export = File('${root.path}/export.json')
        ..writeAsStringSync(jsonEncode({
          'Activity': {
            'Favorite Videos': {
              'FavoriteVideoList': [
                for (var i = 0; i < 5; i++) {'Date': '2026-11-0${i + 1} 10:00:00', 'Link': 'https://www.tiktokv.com/share/video/${7000000000 + i}/'},
              ],
            },
          },
        }));
      final s = service();
      final a = await s.addTikTokFromExport('gab', export.path, limit: 3);
      expect(a.platform, SocialPlatform.tiktok);
      final sug = s.suggestions(accountId: a.id);
      expect(sug.length, 3);
      expect(sug.first.url, contains('7000000004'), reason: 'le plus récent d\'abord');
    });

    test('ajouter : téléchargé, importé, pochette lue, favori trouvé ; copie vers iCloud', () async {
      settings.syncFolder = '${root.path}/icloud';
      final s = service();
      await s.connectYouTube();
      final find = s.suggestions().firstWhere((f) => f.url.endsWith('v1'));
      s.enqueue([find]);
      await pumpEventQueue(times: 50);
      while (s.downloading) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final linked = library.finds.firstWhere((f) => f.id == find.id);
      expect(linked.found, isTrue);
      final t = library.byId(linked.trackId!)!;
      expect(t.title, 'Nuit Bleue v1');
      expect(t.artist, 'Lune Rouge');
      expect(t.artwork, isNotNull, reason: 'miniature à côté du fichier');
      expect(t.ownedCopy, isTrue);
      expect(Directory('${root.path}/icloud').listSync().length, 2);
      expect(calls.any((c) => c.contains('--write-thumbnail')), isTrue);
    });

    test('vidéo supprimée : erreur affichée ; limite d\'espace : file arrêtée', () async {
      final s = service();
      final id = library.db.createAccount(SocialPlatform.youtube, 'x');
      library.addFinds([
        FindEntry(url: 'https://www.youtube.com/watch?v=supprimee', kind: FindKind.like, accountId: id),
        FindEntry(url: 'https://www.youtube.com/watch?v=enorme', kind: FindKind.like, accountId: id),
        FindEntry(url: 'https://www.youtube.com/watch?v=apres', kind: FindKind.like, accountId: id),
      ]);
      final finds = library.finds;
      s.enqueue([finds.firstWhere((f) => f.url.contains('supprimee')), finds.firstWhere((f) => f.url.contains('enorme')), finds.firstWhere((f) => f.url.contains('apres'))]);
      await pumpEventQueue(times: 50);
      while (s.downloading) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final after = library.finds;
      expect(after.firstWhere((f) => f.url.contains('supprimee')).downloadError, 'Vidéo supprimée ou indisponible');
      expect(after.firstWhere((f) => f.url.contains('enorme')).downloadError, startsWith('Limite'));
      expect(after.firstWhere((f) => f.url.contains('apres')).download, isNull, reason: 'file arrêtée, pas téléchargé');
      expect(s.lastError, startsWith('Limite'));
    });

    test('téléchargement automatique à la connexion (option)', () async {
      settings.autoDownload = true;
      final s = service();
      await s.connectYouTube();
      await pumpEventQueue(times: 50);
      while (s.downloading) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(s.suggestions(), isEmpty, reason: 'tous les favoris ont été ajoutés');
      expect(library.tracks.length, 3);
    });

    test('déconnexion : favoris non ajoutés retirés, musique gardée', () async {
      final s = service();
      final a = await s.connectYouTube();
      s.enqueue([s.suggestions().first]);
      await pumpEventQueue(times: 50);
      while (s.downloading) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      s.removeAccount(a);
      expect(s.accounts, isEmpty);
      expect(library.finds.length, 1, reason: 'le favori déjà ajouté reste');
      expect(library.tracks.length, 1);
    });
  });
}
