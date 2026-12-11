import 'dart:convert';
import 'dart:io';

import 'package:flo/core/accounts_service.dart';
import 'package:flo/core/database.dart';
import 'package:flo/core/downloader.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/core/share_inbox.dart';
import 'package:flo/core/smart_import.dart';
import 'package:flo/core/tiktok.dart';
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
    return (200, jsonEncode({'items': [{'snippet': {'title': 'Demo', 'thumbnails': {'default': {'url': 'https://yt3/avatar.jpg'}}}}]}));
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

/// Faux site TikTok : profil et sons favoris (comme lus dans la vue web cachée).
class FakeTikTok extends TikTokBridge {
  List<TikTokSound> sounds = [
    for (var i = 0; i < 4; i++)
      TikTokSound(
        id: '7000$i',
        title: i == 1 ? 'Nuit Bleue (Slowed)' : 'Son $i',
        author: 'créateur$i',
        duration: const Duration(seconds: 30),
        playUrl: 'https://sf16.tiktokcdn.com/obj/son$i.mp3',
        cover: 'https://p16.tiktokcdn.com/avatar$i.jpeg',
      ),
  ];
  final sessions = <String>[];

  /// Pas de réseau : les pages TikTok ne se chargent pas.
  bool offline = false;
  bool noSoundsTab = false;
  TikTokProfile me = const TikTokProfile(uniqueId: 'demo', nickname: 'Demo', avatar: 'https://p16/demo.jpeg');
  TikTokProfile? publicInfo;
  int exportRequests = 0;
  DataExportState exportReply = DataExportState.requested;
  String? exportFile;
  DataExportState? exportWaiting = DataExportState.pending;
  final links = <String>[];
  List<int>? pageBytes;
  final headersAsked = <String>[];

  @override
  Future<Map<String, String>> requestHeaders(String url) async {
    headersAsked.add(url);
    return {'Cookie': 'tt_chain_token=abc'};
  }

  @override
  Future<List<int>?> fetchInPage(String session, String url) async => pageBytes;

  @override
  Future<TikTokProfile> profile(String session) async {
    sessions.add(session);
    if (session == 'expiree') throw TikTokException('Session TikTok expirée', sessionExpired: true);
    return me;
  }

  @override
  Future<TikTokProfile?> publicProfile(String session, String uniqueId) async => publicInfo;

  @override
  Future<DataExportState> requestDataExport(String session) async {
    exportRequests++;
    return exportReply;
  }

  @override
  Future<(String?, DataExportState?)> downloadDataExport(String session, String destDir) async => (exportFile, exportFile == null ? exportWaiting : null);

  @override
  Future<List<TikTokSound>> favoriteSounds(String session, TikTokProfile who, {int? max, void Function(int count)? progress}) async {
    sessions.add(session);
    if (noSoundsTab) throw TikTokException('TikTok n\'affiche pas tes sons favoris sur son site', noSoundsTab: true);
    progress?.call(sounds.length);
    return sounds;
  }

  @override
  Future<TikTokSound?> soundFromLink(String session, String url, {bool urgent = false}) async {
    links.add(url);
    if (offline) throw TikTokException('TikTok injoignable : hors connexion');
    if (url.contains('introuvable')) return null;
    final id = soundIdFromUrl(url) ?? RegExp(r'(\d{6,})').firstMatch(url)?.group(1) ?? '9999';
    return TikTokSound(id: id, title: 'Lien partagé $id', author: 'ami', playUrl: 'https://sf16.tiktokcdn.com/obj/lien$id.mp3', cover: 'https://p/$id.jpeg');
  }
}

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
      expect(await client().profile(t), ('Demo', 'https://yt3/avatar.jpg'));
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
    late FakeTikTok tiktok;
    final downloads = <(String, Map<String, String>?)>[];
    final calls = <List<String>>[];

    /// Faux yt-dlp : -j renvoie les infos ; sinon « télécharge » un fichier.
    Future<(int, String, String)> fakeYtDlp(String exe, List<String> args) async {
      calls.add(args);
      if (args.contains('-U')) return (0, 'yt-dlp is up to date', '');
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
      tiktok = FakeTikTok();
      downloads.clear();
      // Pas de mise hors ligne automatique, sauf dans le test qui la vérifie.
      SharedPreferences.setMockInitialValues({'tiktokOffline': 0});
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
          tiktok: tiktok,
          fetchBytes: (url) async => utf8.encode(url),
          downloadFile: (url, dest, {headers}) async {
            downloads.add((url, headers));
            if (url.contains('casse') || url.contains('refuse')) throw const HttpException('HTTP 403');
            // Contenu d'au moins 1 Ko, comme un vrai son.
            File(dest).writeAsStringSync('mp3 $url ${'.' * 1100}');
          },
        );

    test('connexion YouTube : compte créé, favoris proposés avec nom et image', () async {
      final s = service();
      final a = await s.connectYouTube();
      expect(a.name, 'Demo');
      expect(a.avatar, 'https://yt3/avatar.jpg');
      final sug = s.suggestions(accountId: a.id);
      expect(sug.length, 3);
      expect(sug.first.thumbnail, isNotNull);
      expect(s.favoritesOf(a), 3);
    });

    Future<void> settle(AccountsService s) async {
      for (var i = 0; i < 50 && (s.cloudQueued > 0 || s.cloudDownloads.isNotEmpty); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('Partager › FLŌ : son rangé en tête de « Envoyés à FLŌ » et téléchargé, sans écran', () async {
      final s = service();
      final notes = <ShareResult>[];
      final inbox = ShareInbox(accounts: s, settings: settings, notify: (r) async => notes.add(r));
      inbox.add('Regarde ce son https://www.tiktok.com/@ami/video/7300000000000000001');
      await inbox.run();
      await settle(s);
      final sent = library.playlists.singleWhere((pl) => pl.name == AccountsService.sentPlaylist);
      final first = library.byId(sent.trackIds.single)!;
      expect(first.title, 'Lien partagé 7300000000000000001');
      expect(notes.single.ok, isTrue);
      expect(notes.single.message(), '« Lien partagé 7300000000000000001 » ajouté à Envoyés à FLŌ');
      expect(settings.shareQueue, isEmpty);
      expect(tiktok.links.single, contains('7300000000000000001'));
      expect(downloads.map((d) => d.$1), contains('https://sf16.tiktokcdn.com/obj/lien7300000000000000001.mp3'), reason: 'gardé hors ligne');
      expect(library.isCloud(library.byId(first.id)!), isFalse, reason: 'fichier local après téléchargement');
      // Deuxième envoi : en tête, le premier juste après.
      inbox.add('https://www.tiktok.com/@ami/video/7300000000000000002');
      await inbox.run();
      final again = library.playlists.singleWhere((pl) => pl.name == AccountsService.sentPlaylist);
      expect(again.trackIds.length, 2);
      expect(library.byId(again.trackIds.first)!.title, 'Lien partagé 7300000000000000002');
      expect(again.trackIds.last, first.id);
    });

    test('Partager › FLŌ sans réseau : gardé en attente, ajouté au retour du réseau, même après fermeture', () async {
      final s = service();
      tiktok.offline = true;
      final notes = <ShareResult>[];
      final inbox = ShareInbox(accounts: s, settings: settings, notify: (r) async => notes.add(r));
      inbox.add('https://vm.tiktok.com/ZM7300000000003/');
      await inbox.run();
      expect(notes.single.later, isTrue);
      expect(notes.single.message(), 'Pas de connexion : FLŌ ajoutera le son plus tard');
      expect(settings.shareQueue, ['https://vm.tiktok.com/ZM7300000000003/'], reason: 'pas perdu');
      // FLŌ fermé puis rouvert, réseau revenu : l'envoi est repris tout seul.
      tiktok.offline = false;
      final reopened = ShareInbox(accounts: s, settings: settings, notify: (r) async => notes.add(r));
      expect(reopened.waiting, 1);
      await reopened.run();
      expect(notes.last.ok, isTrue);
      expect(settings.shareQueue, isEmpty);
      expect(library.playlists.where((pl) => pl.name == AccountsService.sentPlaylist).single.trackIds, hasLength(1));
    });

    test('Partager › FLŌ : lien sans son → « À trouver », pas d\'essais sans fin', () async {
      final s = service();
      final inbox = ShareInbox(accounts: s, settings: settings);
      inbox.add('https://www.tiktok.com/@ami/video/introuvable');
      await inbox.run();
      expect(inbox.last!.ok, isFalse);
      expect(inbox.last!.later, isFalse);
      expect(inbox.last!.message(), 'Son introuvable : lien gardé dans « À trouver »');
      expect(settings.shareQueue, isEmpty);
      expect(library.finds.map((f) => f.url), contains('https://www.tiktok.com/@ami/video/introuvable'));
    });

    test('TikTok : connexion dans l\'app, sons favoris en ligne avec image', () async {
      final s = service();
      final a = await s.connectTikTok('cookies-demo');
      expect(a.name, '@demo');
      expect(a.avatar, 'https://p16/demo.jpeg');
      final sounds = s.soundsOf(a);
      expect(sounds.map((t) => t.title), ['Son 0', 'Nuit Bleue (Slowed)', 'Son 2', 'Son 3'], reason: 'ordre des favoris');
      expect(sounds.first.artist, 'créateur0');
      expect(sounds.every(library.isCloud), isTrue);
      expect(sounds.every((t) => t.artwork != null), isTrue, reason: 'photo de l\'auteur du son');
      expect(library.playable(sounds.first), 'https://sf16.tiktokcdn.com/obj/son0.mp3');
      expect(library.missingFiles(), isEmpty, reason: 'un son en ligne n\'est pas un fichier manquant');
      expect(library.playlists.single.name, 'Favoris TikTok · @demo');
      expect(library.playlists.single.trackIds, sounds.map((t) => t.id).toList());
      expect(s.favoritesOf(a), 4);
      // La session est gardée pour les synchronisations suivantes.
      await s.sync(a);
      expect(tiktok.sessions.last, 'cookies-demo');
    });

    test('TikTok : photo de profil gardée sur l\'appareil et pseudo affiché', () async {
      // Profil de session sans photo ni nom : complétés par le profil public.
      final photo = 'https://p16-sign.tiktokcdn.com/tos-avatar/${'a' * 120}.jpeg';
      tiktok.me = const TikTokProfile(uniqueId: 'demo', nickname: '');
      tiktok.publicInfo = TikTokProfile(uniqueId: 'demo', nickname: 'Démo Officiel', avatar: photo);
      final s = service();
      final a = await s.connectTikTok('c');
      expect(a.name, '@demo');
      expect(a.displayName, 'Démo Officiel');
      expect(a.avatar, isNot(startsWith('http')), reason: 'les liens de photo TikTok expirent');
      expect(a.avatar, startsWith('avatar-'), reason: 'nom seul : le dossier de l\'app change à chaque mise à jour iPhone');
      expect(s.avatarFile(a.avatar)!.readAsStringSync(), photo);
    });

    test('TikTok : compte connecté avant la 1.7 complété à la synchro', () async {
      final photo = 'https://p16-sign.tiktokcdn.com/tos-avatar/${'b' * 120}.jpeg';
      tiktok.me = const TikTokProfile(uniqueId: 'demo', nickname: '');
      final s = service();
      final a = await s.connectTikTok('c');
      expect(a.avatar, isNull);
      expect(a.displayName, '@demo');
      tiktok.publicInfo = TikTokProfile(uniqueId: 'demo', nickname: 'Démo', avatar: photo);
      // Nouvelle session de l'app (profil relu une fois par session).
      final s2 = service();
      await s2.sync(s2.accounts.single);
      await pumpEventQueue(times: 40);
      final b = s2.accounts.single;
      expect(b.displayName, 'Démo');
      expect(s2.avatarFile(b.avatar)!.existsSync(), isTrue);
    });

    test('TikTok : photo gardée sous un ancien chemin complet (1.7.0) retrouvée après mise à jour', () async {
      final s = service();
      final id = library.db.createAccount(SocialPlatform.tiktok, '@demo',
          avatar: '/var/mobile/Containers/Data/Application/ANCIEN-DOSSIER/Library/Application Support/artwork/avatar-123.jpg',
          auth: '{"session":"c","uniqueId":"demo","nickname":"Démo"}');
      File('${library.paths.artworkDir.path}/avatar-123.jpg').writeAsBytesSync([1, 2, 3]);
      final a = s.accounts.firstWhere((x) => x.id == id);
      expect(s.avatarFile(a.avatar), isNotNull, reason: 'même nom, nouveau dossier');
      await s.sync(a);
      await pumpEventQueue(times: 20);
      expect(s.accounts.firstWhere((x) => x.id == id).avatar, 'avatar-123.jpg');
    });

    test('TikTok : connexion seule → export demandé, puis importé tout seul quand il est prêt', () async {
      tiktok.noSoundsTab = true;
      final s = service();
      final a = await s.connectTikTok('c');
      await pumpEventQueue(times: 40);
      expect(tiktok.exportRequests, 1, reason: 'demandé dès la connexion, sans rien faire');
      expect(s.exportStateOf(a), DataExportState.requested);
      expect(s.exportBusy, isFalse);
      // Pas encore prêt : rien d'importé, état « en attente ».
      expect(await s.checkExport(), 0);
      expect(s.exportStateOf(a), DataExportState.pending);
      // Synchro suivante : pas de nouvelle demande pendant l'attente.
      await s.sync(s.accounts.single);
      await pumpEventQueue(times: 40);
      expect(tiktok.exportRequests, 1);
      // Prêt : téléchargé et importé, sons favoris disponibles.
      tiktok.exportFile = (File('${root.path}/export.json')
            ..writeAsStringSync(jsonEncode({
              'Likes and Favorites': {
                'Favorite Sounds': {
                  'FavoriteSoundList': [
                    {'Date': '2026-11-02 10:00:00', 'Link': 'https://m.tiktok.com/h5/share/music/7000000001.html'},
                    {'Date': '2026-11-05 10:00:00', 'Link': 'https://m.tiktok.com/h5/share/music/7000000002.html'},
                  ],
                },
              },
            })))
          .path;
      expect(await s.checkExport(), 2);
      expect(s.soundsOf(a).length, 2);
      expect(s.exportImported, 2, reason: 'message « sons importés »');
      expect(s.exportStateOf(a), isNull);
      // Rien à vérifier ensuite, et pas de nouvelle demande la même semaine.
      expect(await s.checkExport(), 0);
      await s.sync(s.accounts.single);
      await pumpEventQueue(times: 40);
      expect(tiktok.exportRequests, 1);
    });

    test('TikTok : export expiré sans être récupéré → redemandé tout seul', () async {
      tiktok.noSoundsTab = true;
      final s = service();
      final a = await s.connectTikTok('c');
      await pumpEventQueue(times: 40);
      expect(tiktok.exportRequests, 1);
      // 3 jours plus tard : TikTok prépare encore, pas de nouvelle demande.
      settings.tiktokExportRequestedAt = DateTime.now().subtract(const Duration(days: 3)).millisecondsSinceEpoch;
      expect(await s.checkExport(), 0);
      expect(tiktok.exportRequests, 1);
      // 6 jours sans fichier : il a pu expirer (TikTok le garde ~4 jours) → redemandé.
      settings.tiktokExportRequestedAt = DateTime.now().subtract(const Duration(days: 6)).millisecondsSinceEpoch;
      expect(await s.checkExport(), 0);
      expect(tiktok.exportRequests, 2);
      expect(DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(settings.tiktokExportRequestedAt)).inMinutes, 0, reason: 'nouvelle attente');
      expect(s.exportStateOf(a), DataExportState.requested);
    });

    test('TikTok : export à confirmer → état « à récupérer »', () async {
      tiktok.noSoundsTab = true;
      tiktok.exportWaiting = DataExportState.needsUser;
      final s = service();
      final a = await s.connectTikTok('c');
      await pumpEventQueue(times: 40);
      expect(await s.checkExport(), 0);
      expect(s.exportStateOf(a), DataExportState.needsUser);
    });

    test('TikTok : resynchronisation (son retiré des favoris) et même compte reconnecté', () async {
      final s = service();
      final a = await s.connectTikTok('c1');
      tiktok.sounds = [tiktok.sounds[2], tiktok.sounds[0]];
      await s.sync(s.accounts.single);
      expect(s.soundsOf(a).map((t) => t.title), ['Son 2', 'Son 0']);
      expect(library.tracks.length, 2);
      await s.connectTikTok('c2');
      expect(s.accounts.length, 1, reason: 'même compte : pas de doublon');
      expect(tiktok.sessions.last, 'c2');
    });

    test('TikTok : hors ligne (N sons), même titre gardé, limite d\'espace respectée', () async {
      final s = service();
      final a = await s.connectTikTok('c');
      final sounds = s.soundsOf(a);
      final ids = sounds.map((t) => t.id).toList();
      library.toggleFavorite(sounds.first);
      expect(s.estimateBytes(sounds.take(2)), 2 * (30 * 16000 + 32000));
      s.downloadSounds(sounds.take(2));
      await pumpEventQueue(times: 50);
      while (s.cloudQueued > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final after = s.soundsOf(a);
      expect(after.map((t) => t.id), ids, reason: 'mêmes titres (favoris, playlists)');
      expect(library.isCloud(after[0]), isFalse);
      expect(library.isCloud(after[1]), isFalse);
      expect(library.isCloud(after[2]), isTrue);
      expect(after[0].favorite, isTrue);
      expect(after[0].ownedCopy, isTrue);
      expect(File(library.playable(after[0])).readAsStringSync(), contains('son0.mp3'));
      expect(library.playable(after[0]), endsWith('[tiktok-70000].mp3'));

      // Limite d'espace : la file s'arrête, mais rien n'est perdu.
      settings.storageLimitGb = 1;
      library.db.raw.execute('UPDATE tracks SET file_size = ? WHERE id = ?', [1073741824, after[0].id]);
      library.reload();
      s.downloadSounds(after.skip(2));
      await pumpEventQueue(times: 50);
      while (s.soundsDownloading) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(s.downloadStalled, startsWith('Limite'));
      expect(s.lastError, contains('Limite d\'espace'));
      expect(s.cloudQueued, 2, reason: 'les deux sons attendent');
      expect(library.db.downloadQueue(), hasLength(2), reason: 'file gardée même si l\'app est fermée');

      // Place faite (limite relevée) : la file reprend d'elle-même.
      settings.storageLimitGb = 0;
      s.pauseDownloads(false);
      await pumpEventQueue(times: 50);
      while (s.cloudQueued > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(library.isCloud(library.byId(after[2].id)!), isFalse);
      expect(library.isCloud(library.byId(after[3].id)!), isFalse);
      expect(library.db.downloadQueue(), isEmpty);
    });

    test('file de téléchargement : reprise après fermeture de l\'app, pause, échecs relancés', () async {
      final s = service();
      final a = await s.connectTikTok('c');
      final sounds = s.soundsOf(a).where(library.isCloud).toList();
      s.pauseDownloads(true);
      s.downloadSounds(sounds);
      expect(s.cloudQueued, sounds.length);
      expect(s.soundsDownloading, isFalse, reason: 'en pause');

      // App fermée puis rouverte : nouvelle instance, même base.
      settings.downloadsPaused = false;
      final s2 = service();
      expect(s2.cloudQueued, 0);
      s2.resumeDownloads();
      expect(s2.cloudQueued, sounds.length);
      await pumpEventQueue(times: 50);
      while (s2.cloudQueued > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(sounds.where((t) => library.isCloud(library.byId(t.id)!)), isEmpty);
      expect(library.db.downloadQueue(), isEmpty);
    });

    test('TikTok : déconnexion, sons en ligne retirés, sons téléchargés gardés ; lien partagé ajouté en tête', () async {
      final s = service();
      final a = await s.connectTikTok('c');
      final added = await s.addTikTokLink(a, 'https://www.tiktok.com/music/lien-9999');
      expect(added!.title, 'Lien partagé 9999');
      expect(s.soundsOf(a).first.id, added.id);
      expect(library.playlists.single.trackIds.first, added.id);
      s.downloadSounds([s.soundsOf(a)[1]]);
      await pumpEventQueue(times: 50);
      while (s.cloudQueued > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      s.removeAccount(a);
      expect(s.accounts, isEmpty);
      expect(library.tracks.length, 1);
      expect(library.isCloud(library.tracks.single), isFalse);
    });

    test('TikTok : profil lu pendant la connexion (pas de nouvelle lecture cachée)', () async {
      final s = service();
      final a = await s.connectTikTok('cookies', profile: const TikTokProfile(uniqueId: 'lina', nickname: 'Lina', avatar: 'https://p16/lina.jpeg'));
      expect(a.name, '@lina');
      expect(a.avatar, 'https://p16/lina.jpeg');
      expect(tiktok.sessions, ['cookies'], reason: 'seulement la lecture des favoris');
      expect(s.soundsOf(a).length, 4);
    });

    test('TikTok : son sans lien audio, relu sur sa page après la synchronisation', () async {
      tiktok.sounds = [const TikTokSound(id: '5', title: 'Sans lien', cover: 'https://p/x.jpeg')];
      final s = service();
      final a = await s.connectTikTok('c');
      await pumpEventQueue(times: 50);
      final t = s.soundsOf(a).single;
      expect(library.playable(t), 'https://sf16.tiktokcdn.com/obj/lien9999.mp3');
      expect(await s.refreshSound(t), isTrue);
    });

    test('lien collé : TikTok devient un son jouable (nom, image), le reste va dans « À trouver »', () async {
      final s = service();
      final res = await s.addLinks('Écoute ça https://vm.tiktok.com/ZMabc/ et https://www.youtube.com/watch?v=abcdefghijk !');
      expect(res.length, 2);
      final t = res.first.track!;
      expect(t.title, 'Lien partagé 9999');
      expect(t.artist, 'ami');
      expect(t.artwork, isNotNull);
      expect(library.isCloud(t), isTrue);
      expect(library.playable(t), 'https://sf16.tiktokcdn.com/obj/lien9999.mp3');
      expect(library.tracks.any((x) => x.id == t.id), isTrue, reason: 'dans la bibliothèque, jouable');
      expect(res[1].track, isNull);
      expect(res[1].find, isNotNull);
      expect(library.finds.single.url, contains('youtube.com'));
      // Page TikTok illisible : gardé dans « À trouver », avec la raison.
      final miss = await s.addLinks('https://www.tiktok.com/@x/video/introuvable');
      expect(miss.single.track, isNull);
      expect(miss.single.error, 'Aucun son trouvé sur cette page TikTok');
    });

    test('anciens liens TikTok « à trouver » convertis en sons jouables', () async {
      final s = service();
      library.addFinds([
        FindEntry(url: 'https://www.tiktok.com/music/Nuit-Bleue-7000000001', kind: FindKind.sound),
        FindEntry(url: 'https://www.youtube.com/watch?v=abcdefghijk', kind: FindKind.like),
      ]);
      expect(await s.resolveTikTokFinds(), 1);
      final tiktokFind = library.finds.firstWhere((f) => f.url.contains('tiktok'));
      expect(tiktokFind.found, isTrue);
      expect(library.byId(tiktokFind.trackId!)!.title, 'Lien partagé 7000000001');
      expect(library.finds.firstWhere((f) => f.url.contains('youtube')).found, isFalse);
    });

    test('site sans Favoris › Sons : compte signalé ; export importé, sons complétés en arrière-plan', () async {
      tiktok.noSoundsTab = true;
      final s = service();
      final a = await s.connectTikTok('c');
      expect(s.needsExport, contains(a.id));
      expect(s.soundsOf(a), isEmpty);
      final export = File('${root.path}/user_data.json')
        ..writeAsStringSync(jsonEncode({
          'Activity': {
            'Favorite Sounds': {
              'FavoriteSoundList': [
                {'Date': '2026-11-02 10:00:00', 'Link': 'https://www.tiktok.com/music/Nuit-Bleue-Slowed-7000000001'},
                {'Date': '2026-11-05 10:00:00', 'Link': 'https://www.tiktok.com/music/son-original-7000000002'},
              ],
            },
            'Favorite Videos': {
              'FavoriteVideoList': [
                {'Date': '2026-11-01 10:00:00', 'Link': 'https://www.tiktokv.com/share/video/7100000000/'},
              ],
            },
          },
        }));
      expect(await s.importFavoriteSoundsExport(export.path, into: a), 2);
      await pumpEventQueue(times: 80);
      final sounds = s.soundsOf(a);
      expect(sounds.length, 2, reason: 'seulement les sons, pas les vidéos');
      // Le plus récent d'abord ; nom, auteur, image et audio relus sur la page du son.
      expect(sounds.first.title, 'Lien partagé 7000000002');
      expect(sounds.first.artist, 'ami');
      expect(sounds.first.artwork, isNotNull);
      expect(library.playable(sounds.last), 'https://sf16.tiktokcdn.com/obj/lien7000000001.mp3');
      expect(library.playlists.single.name, 'Favoris TikTok · @demo');
    });

    test('téléchargement refusé (lien expiré) : lien relu puis second essai réussi', () async {
      tiktok.sounds = [const TikTokSound(id: '7000000003', title: 'Expiré', author: 'x', playUrl: 'https://sf/casse.mp3', cover: 'https://p/x.jpeg', duration: Duration(seconds: 20))];
      final s = service();
      final a = await s.connectTikTok('c');
      await pumpEventQueue(times: 20);
      final t = s.soundsOf(a).single;
      expect(library.playable(t), 'https://sf/casse.mp3');
      s.downloadSounds([t]);
      await pumpEventQueue(times: 50);
      while (s.cloudQueued > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final after = library.byId(t.id)!;
      expect(library.isCloud(after), isFalse, reason: 'téléchargé au second essai');
      expect(File(library.playable(after)).readAsStringSync(), contains('lien7000000003.mp3'));
      expect(s.cloudDownloads[t.id], isNull);
    });

    test('écoute d\'un son en ligne : audio téléchargé avec les cookies TikTok, vérifié, gardé en cache', () async {
      final s = service();
      final a = await s.connectTikTok('c');
      final t = s.soundsOf(a).first;
      final path = await s.audioFor(t);
      expect(path, endsWith('.mp3'));
      expect(File(path).readAsStringSync(), contains('son0.mp3'));
      expect(downloads.last.$2, {'Cookie': 'tt_chain_token=abc'}, reason: 'cookies de la session TikTok');
      expect(library.playable(t), path, reason: 'le lecteur ouvre le fichier, pas le lien');
      final n = downloads.length;
      expect(await s.audioFor(t), path);
      expect(downloads.length, n, reason: 'cache : pas de second téléchargement');
    });

    test('lien refusé deux fois : téléchargé depuis une page TikTok ; sinon raison claire', () async {
      tiktok.sounds = [const TikTokSound(id: '7000000004', title: 'Refusé', playUrl: 'https://sf/refuse.mp3')];
      final s = service();
      final a = await s.connectTikTok('c');
      final t = s.soundsOf(a).single;
      // La page relit un lien… lui aussi refusé ; la page TikTok, elle, renvoie le son.
      tiktok.sounds = tiktok.sounds;
      tiktok.pageBytes = [...utf8.encode('ID3'), 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, ...List.filled(2000, 7)];
      final s2 = FakeRefusing(tiktok);
      final svc = AccountsService(
        library: library,
        settings: settings,
        tiktok: s2,
        fetchBytes: (url) async => null,
        downloadFile: (url, dest, {headers}) async => throw const HttpException('HTTP 403'),
      );
      final path = await svc.audioFor(t);
      expect(path, endsWith('.mp3'));
      tiktok.pageBytes = utf8.encode('<html>blocked</html>');
      library.cachedCloudFile(t)!.deleteSync();
      await expectLater(svc.audioFor(t), throwsA(isA<DownloadException>().having((e) => e.message, 'message', contains('Son illisible depuis TikTok'))));
      expect(a.id, isPositive);
    });

    test('export : liens courts de sons lus en arrière-plan ; sans sons favoris, détail et sons des vidéos', () async {
      final s = service();
      final a = await s.connectTikTok('c');
      final withShort = File('${root.path}/court.json')
        ..writeAsStringSync(jsonEncode({
          'Likes and Favorites': {
            'Favorite Sounds': {
              'FavoriteSoundList': [
                {'date': '2026-11-03 10:00:00', 'link': 'https://vm.tiktok.com/ZMcourt/'},
                {'date': '2026-11-02 10:00:00', 'link': 'https://www.tiktokv.com/share/music/7000000009.html'},
              ],
            },
          },
        }));
      final r1 = await s.importTikTokExport(withShort.path, into: a);
      expect(r1.sounds, 2);
      await pumpEventQueue(times: 120);
      final titles = s.soundsOf(a).map((t) => t.title).toList();
      expect(titles, contains('Lien partagé 7000000009'), reason: 'lien de partage : identifiant lu, nom relu sur la page');
      expect(titles, contains('Lien partagé 9999'), reason: 'lien court : lu sur sa page');

      final noSounds = File('${root.path}/sans_sons.json')
        ..writeAsStringSync(jsonEncode({
          'Activity': {
            'Like List': {
              'ItemFavoriteList': [
                {'Date': '2026-11-01 10:00:00', 'Link': 'https://www.tiktokv.com/share/video/7100000001/'},
                {'Date': '2026-11-02 10:00:00', 'Link': 'https://www.tiktokv.com/share/video/7100000002/'},
              ],
            },
          },
        }));
      final r2 = await s.importTikTokExport(noSounds.path, into: a);
      expect(r2.sounds, 0);
      expect(r2.summary, {'TikTok · vidéos aimées': 2});
      expect(r2.videoLinks.length, 2);
      final before = s.soundsOf(a).length;
      await s.importVideoSounds(r2.videoLinks, into: a);
      expect(s.soundsOf(a).length, greaterThan(before));
    });

    test('export au format réel (h5/share/music, des milliers de sons) : import rapide, limite, détails progressifs', () async {
      final s = service();
      final export = File('${root.path}/user_data_tiktok.json')
        ..writeAsStringSync(jsonEncode({
          'Likes and Favorites': {
            'Favorite Effects': {
              'FavoriteEffectsList': [
                {'Date': '2026-11-01 10:00:00', 'EffectLink': 'https://m.tiktok.com/share/stickers/detail/123456.html'},
              ],
            },
            'Favorite Sounds': {
              'FavoriteSoundList': [
                for (var i = 0; i < 3000; i++)
                  {'Date': '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')} 10:00:${(i % 60).toString().padLeft(2, '0')}', 'Link': 'https://m.tiktok.com/h5/share/music/${7000000000000000000 + i}.html'},
              ],
            },
            'Favorite Videos': {
              'App': 1,
              'FavoriteVideoList': [
                {'Date': '2026-11-01 10:00:00', 'Link': 'https://www.tiktokv.com/share/video/7100000000000000001/'},
              ],
            },
          },
        }));
      final preview = s.previewTikTokExport(export.path);
      expect(preview.sounds, 3000);
      expect(preview.summary['TikTok · sons favoris'], 3000);
      final sw = Stopwatch()..start();
      final r = await s.importTikTokExport(export.path, limit: 1000);
      expect(r.sounds, 1000);
      expect(sw.elapsed, lessThan(const Duration(seconds: 10)));
      final a = s.accounts.single;
      final sounds = s.soundsOf(a);
      expect(sounds.length, 1000);
      expect(sounds.first.title, 'Son TikTok', reason: 'pas de nom dans ces liens');
      expect(library.needsDetails(sounds.first), isTrue);
      // Détails des premiers sons lus en arrière-plan (plusieurs par page).
      await pumpEventQueue(times: 300);
      final after = s.soundsOf(a);
      expect(after.first.title, startsWith('Lien partagé'));
      expect(after.first.artist, 'ami');
      expect(library.needsDetails(after.first), isFalse);
      expect(library.needsDetails(after.last), isTrue, reason: 'les autres : à l\'affichage');
      // Un son affiché est demandé en priorité.
      s.wantDetails([after.last], first: true);
      await pumpEventQueue(times: 100);
      expect(library.needsDetails(library.byId(after.last.id)!), isFalse);
    });

    test('réimport d\'un export plus grand : seuls les nouveaux sons sont ajoutés, rien n\'est perdu', () async {
      final s = service();
      File exportOf(int n, String name) => File('${root.path}/$name.json')
        ..writeAsStringSync(jsonEncode({
          'Likes and Favorites': {
            'Favorite Sounds': {
              'FavoriteSoundList': [
                for (var i = 0; i < n; i++)
                  {'Date': DateTime(2026, 1, 1).add(Duration(minutes: i)).toString().substring(0, 19), 'Link': 'https://m.tiktok.com/h5/share/music/${7000000000000000000 + i}.html'},
                {'Date': '2026-01-01 00:00:00', 'Link': 'https://vm.tiktok.com/ZMcourt/'},
              ],
            },
          },
        }));
      await s.importTikTokExport(exportOf(1800, 'ancien').path);
      await pumpEventQueue(times: 200);
      final a = s.accounts.single;
      expect(s.soundsOf(a).length, 1801);
      // Un son déjà complété (nom, audio) et téléchargé avant le réimport.
      final known = s.soundsOf(a).firstWhere((t) => !library.needsDetails(t));
      final named = known.title;
      final before = library.tracks.length;
      final shortReads = tiktok.links.where((l) => l.contains('ZMcourt')).length;
      expect(shortReads, 1);

      final r = await s.importTikTokExport(exportOf(2000, 'nouveau').path);
      await pumpEventQueue(times: 200);
      expect(r.sounds, 2001);
      expect(library.tracks.length - before, 200, reason: 'seuls les 200 nouveaux sons');
      expect(s.soundsOf(a).length, 2001);
      expect(library.byId(known.id)!.title, named, reason: 'détails gardés');
      expect(library.cloudOf(known.id)!.url, isNotNull, reason: 'lien audio gardé');
      expect(tiktok.links.where((l) => l.contains('ZMcourt')).length, 1, reason: 'lien court déjà lu : pas relu');
      expect(s.soundsOf(a).first.title, isNot('Son TikTok'), reason: 'les plus récents (nouveaux) en tête, complétés');
    });

    test('20 000 sons : import, réimport et rechargement restent rapides', () async {
      final s = service();
      File exportOf(int n, String name) => File('${root.path}/$name.json')
        ..writeAsStringSync(jsonEncode({
          'Likes and Favorites': {
            'Favorite Sounds': {
              'FavoriteSoundList': [
                for (var i = 0; i < n; i++)
                  {'Date': DateTime(2026, 1, 1).add(Duration(minutes: i)).toString().substring(0, 19), 'Link': 'https://m.tiktok.com/h5/share/music/${7000000000000000000 + i}.html'},
              ],
            },
          },
        }));
      final sw = Stopwatch()..start();
      final r = await s.importTikTokExport(exportOf(20000, 'gros').path);
      final importTime = sw.elapsed;
      expect(r.sounds, 20000);
      expect(library.tracks.length, 20000);

      sw.reset();
      library.reload();
      final reloadTime = sw.elapsed;
      sw.reset();
      expect(s.soundsOf(s.accounts.single).length, 20000);
      final listTime = sw.elapsed;

      sw.reset();
      final again = await s.importTikTokExport(exportOf(20000, 'gros').path);
      final reimportTime = sw.elapsed;
      expect(again.sounds, 20000);
      expect(library.tracks.length, 20000, reason: 'aucun doublon');
      // ignore: avoid_print
      print('20 000 sons : import $importTime, rechargement $reloadTime, liste $listTime, réimport $reimportTime');
      expect(importTime, lessThan(const Duration(seconds: 60)));
      expect(reloadTime, lessThan(const Duration(seconds: 5)));
      expect(listTime, lessThan(const Duration(seconds: 2)));
      expect(reimportTime, lessThan(const Duration(seconds: 60)));
    });

    test('lien repartagé : le son est retrouvé tout de suite, sans relire TikTok', () async {
      final s = service();
      const url = 'https://www.tiktok.com/@ami/video/7311111111111111111?is_from_webapp=1&_t=abc';
      final first = (await s.addLinks(url)).single.track!;
      final reads = tiktok.links.length;
      final again = await s.addLinks('https://www.tiktok.com/@ami/video/7311111111111111111?_t=autre');
      expect(again.single.track!.id, first.id);
      expect(tiktok.links.length, reads);
      expect(library.db.linksOf(first.id), ['https://www.tiktok.com/@ami/video/7311111111111111111']);

      // Options du son : le son et la vidéo d'origine, même une fois téléchargé.
      expect(library.originOf(first.id), 'https://www.tiktok.com/@ami/video/7311111111111111111');
      expect(library.soundPageOf(first.id), isNotNull);
      s.downloadSounds([first]);
      await pumpEventQueue();
      while (s.cloudQueued > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final local = library.byId(first.id)!;
      expect(library.isCloud(local), isFalse);
      expect(library.originOf(local.id), 'https://www.tiktok.com/@ami/video/7311111111111111111');
      expect(library.soundPageOf(local.id), isNotNull);
    });

    test('son venu d\'un export (sans page) : lien du son reconstitué', () async {
      final s = service();
      final export = File('${root.path}/un.json')
        ..writeAsStringSync(jsonEncode({
          'Likes and Favorites': {
            'Favorite Sounds': {
              'FavoriteSoundList': [
                {'Date': '2026-11-02 10:00:00', 'Link': 'https://m.tiktok.com/h5/share/music/7000000000000000042.html'},
              ],
            },
          },
        }));
      await s.importTikTokExport(export.path);
      final t = s.soundsOf(s.accounts.single).single;
      expect(library.soundPageOf(t.id), contains('7000000000000000042'));
      expect(library.originOf(t.id), isNull);
    });

    test('sons TikTok hors ligne automatiquement : les N plus récents après la synchronisation', () async {
      settings.tiktokOffline = 2;
      final s = service();
      final a = await s.connectTikTok('c');
      await pumpEventQueue(times: 50);
      while (s.cloudQueued > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final sounds = s.soundsOf(a);
      expect(sounds.take(2).every((t) => !library.isCloud(t)), isTrue, reason: 'les 2 plus récents téléchargés');
      expect(sounds.skip(2).every(library.isCloud), isTrue, reason: 'les autres restent en ligne');
    });

    test('export TikTok repéré dans Téléchargements : importé une seule fois, sans rien demander', () async {
      final s = service();
      await s.connectTikTok('c');
      final downloads = Directory('${root.path}/Downloads')..createSync();
      File('${downloads.path}/photo.jpg').writeAsStringSync('pas un export');
      File('${downloads.path}/user_data_tiktok.json').writeAsStringSync(jsonEncode({
        'Likes and Favorites': {
          'Favorite Sounds': {
            'FavoriteSoundList': [
              for (var i = 0; i < 5; i++) {'Date': '2026-11-0${i + 1} 10:00:00', 'Link': 'https://m.tiktok.com/h5/share/music/${7300000000000000000 + i}.html'},
            ],
          },
        },
      }));
      expect(AccountsService.looksLikeTikTokExport('C:/Users/x/Downloads/TikTok_Data_1733.zip'), isTrue);
      expect(AccountsService.looksLikeTikTokExport('/x/photo.jpg'), isFalse);
      expect(await s.scanForTikTokExport(folders: [downloads]), 5);
      expect(s.exportImported, 5);
      expect(await s.scanForTikTokExport(folders: [downloads]), 0, reason: 'déjà importé');
      expect(s.soundsOf(s.accounts.single).length, greaterThanOrEqualTo(5));
    });

    test('TikTok : session expirée, erreur claire', () async {
      final s = service();
      expect(() => s.connectTikTok('expiree'), throwsA(isA<TikTokException>()));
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

/// Faux TikTok dont la page relit toujours un lien refusé.
class FakeRefusing extends TikTokBridge {
  FakeRefusing(this.inner);
  final FakeTikTok inner;
  @override
  Future<TikTokProfile> profile(String session) => inner.profile(session);
  @override
  Future<List<TikTokSound>> favoriteSounds(String session, TikTokProfile who, {int? max, void Function(int count)? progress}) =>
      inner.favoriteSounds(session, who, max: max, progress: progress);
  @override
  Future<TikTokSound?> soundFromLink(String session, String url, {bool urgent = false}) async =>
      const TikTokSound(id: '7000000004', title: 'Refusé', playUrl: 'https://sf/refuse2.mp3');
  @override
  Future<List<int>?> fetchInPage(String session, String url) => inner.fetchInPage(session, url);
}
