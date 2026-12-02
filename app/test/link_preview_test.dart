import 'dart:convert';
import 'dart:io';

import 'package:flo/core/database.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/link_preview.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/core/smart_import.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Faux réseau : lien court TikTok redirigé, réponses oEmbed TikTok et YouTube.
final calls = <Uri>[];
Future<(int, String, String?)> fakeGet(Uri uri) async {
  calls.add(uri);
  if (uri.host == 'vm.tiktok.com') return (301, '', 'https://www.tiktok.com/@dj/video/7000000000000000001?_r=1');
  if (uri.path == '/oembed' && uri.host == 'www.tiktok.com') {
    final target = uri.queryParameters['url']!;
    if (target.contains('7000000000000000001')) {
      return (200, jsonEncode({'version': '1.0', 'type': 'video', 'title': 'ce son 🔥 #nuitbleue', 'author_name': 'dj.lune'}), null);
    }
    return (404, '{}', null);
  }
  if (uri.host == 'www.youtube.com' && uri.path == '/oembed') {
    return (200, jsonEncode({'title': 'Lune Rouge - Nuit Bleue (Official Video)', 'author_name': 'Lune Rouge'}), null);
  }
  return (404, '', null);
}

void main() {
  setUp(calls.clear);

  test('lien court TikTok résolu puis légende lue', () async {
    final p = await fetchLinkPreview('https://vm.tiktok.com/ZMabc/', get: fakeGet);
    expect(p?.caption, 'ce son 🔥 #nuitbleue');
    expect(p?.author, 'dj.lune');
    expect(calls.last.queryParameters['url'], contains('/video/7000000000000000001'));
  });

  test('vidéo indisponible ou plateforme non prise en charge : null', () async {
    expect(await fetchLinkPreview('https://www.tiktok.com/@x/video/1', get: fakeGet), isNull);
    expect(await fetchLinkPreview('https://www.instagram.com/reel/abc/', get: fakeGet), isNull);
    expect(calls.where((u) => u.host.contains('instagram')), isEmpty, reason: 'rien n\'est envoyé à Instagram');
  });

  test('YouTube : « Artiste - Titre (Official Video) » → titre du morceau', () {
    final p = const LinkPreview(caption: 'Lune Rouge - Nuit Bleue (Official Video)');
    expect(songTitleFromPreview(SocialPlatform.youtube, p), 'Lune Rouge - Nuit Bleue');
    expect(songTitleFromPreview(SocialPlatform.tiktok, p), isNull, reason: 'légende TikTok non fiable');
  });

  test('bibliothèque : légendes enregistrées, titre YouTube associé automatiquement', () async {
    SharedPreferences.setMockInitialValues({});
    final s = await Settings.load();
    final root = Directory.systemTemp.createTempSync('flo_preview');
    final db = FloDatabase.inMemory();
    final f = File('${root.path}/a.mp3')..writeAsStringSync('x');
    db.insertTrack(path: f.path, title: 'Nuit Bleue', artist: 'Lune Rouge');
    final lib = Library(db, FloPaths.forTest(root), s);
    lib.addFinds(const [
      FindEntry(url: 'https://vm.tiktok.com/ZMabc/', kind: FindKind.like),
      FindEntry(url: 'https://www.youtube.com/watch?v=xyz', kind: FindKind.shared),
    ]);
    final n = await lib.fetchPreviews(lib.finds, get: fakeGet, pause: Duration.zero);
    expect(n, 2);
    final tiktok = lib.finds.firstWhere((x) => x.url.contains('tiktok'));
    expect(tiktok.caption, 'ce son 🔥 #nuitbleue');
    expect(tiktok.searchTerm, 'ce son 🔥 #nuitbleue');
    expect(tiktok.found, isFalse);
    final yt = lib.finds.firstWhere((x) => x.url.contains('youtube'));
    expect(yt.title, 'Lune Rouge - Nuit Bleue');
    expect(yt.found, isTrue, reason: 'déjà dans la bibliothèque : rien à retélécharger');
    root.deleteSync(recursive: true);
  });
}
