import 'dart:io';

import 'package:flo/core/database.dart';
import 'package:flo/core/duplicates.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/models.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/core/smart_import.dart';
import 'package:flo/core/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const gb = 1024 * 1024 * 1024;

void main() {
  group('Smart Import : liens et exports', () {
    test('plateformes', () {
      expect(detectPlatform('https://www.tiktok.com/@a/video/1'), SocialPlatform.tiktok);
      expect(detectPlatform('https://vm.tiktok.com/ZM123/'), SocialPlatform.tiktok);
      expect(detectPlatform('https://www.tiktokv.com/share/video/1/'), SocialPlatform.tiktok);
      expect(detectPlatform('https://www.instagram.com/reel/abc/'), SocialPlatform.instagram);
      expect(detectPlatform('https://youtu.be/xyz'), SocialPlatform.youtube);
      expect(detectPlatform('https://music.youtube.com/watch?v=1'), SocialPlatform.youtube);
      expect(detectPlatform('https://open.spotify.com/track/1'), SocialPlatform.spotify);
      expect(detectPlatform('https://example.com'), SocialPlatform.other);
    });

    test('liens dans un texte partagé', () {
      expect(extractUrls('Regarde ça ! https://vm.tiktok.com/ZM1/ trop bien (https://youtu.be/x).'),
          ['https://vm.tiktok.com/ZM1/', 'https://youtu.be/x']);
    });

    test('export TikTok JSON : favoris, j\'aime, sons, du plus récent au plus ancien', () {
      const json = '''
{"Activity": {
  "Like List": {"ItemFavoriteList": [
    {"date": "2026-11-01 10:00:00", "link": "https://www.tiktokv.com/share/video/1/"},
    {"date": "2026-11-20 10:00:00", "link": "https://www.tiktokv.com/share/video/2/"}
  ]},
  "Favorite Videos": {"FavoriteVideoList": [
    {"Date": "2026-11-25 08:00:00", "Link": "https://www.tiktokv.com/share/video/3/"}
  ]},
  "Favorite Sounds": {"FavoriteSoundList": [
    {"Date": "2026-10-01 08:00:00", "Link": "https://www.tiktok.com/music/son-123"}
  ]}
}}''';
      final e = parseDataExport(json);
      expect(e.map((x) => x.url.split('/').where((s) => s.isNotEmpty).last), ['3', '2', '1', 'son-123']);
      expect(e.first.kind, FindKind.favorite);
      expect(e[1].kind, FindKind.like);
      expect(e.last.kind, FindKind.sound);
      expect(e.first.date, DateTime.parse('2026-11-25 08:00:00'));
    });

    test('export TikTok TXT', () {
      const txt = 'Favorite Videos\nDate: 2026-11-02 10:00:00\nLink: https://www.tiktokv.com/share/video/9/\n\n'
          'Date: 2026-11-03 10:00:00\nLink: https://www.tiktokv.com/share/video/10/\n';
      final e = parseDataExport(txt);
      expect(e.length, 2);
      expect(e.first.url, contains('/10/'));
      expect(e.first.kind, FindKind.favorite);
    });

    test('export Instagram JSON (horodatage en secondes)', () {
      const json = '''
{"likes_media_likes": [
  {"title": "artiste", "string_list_data": [{"href": "https://www.instagram.com/reel/A/", "value": "x", "timestamp": 1764000000}]},
  {"title": "autre", "string_list_data": [{"href": "https://www.instagram.com/reel/B/", "value": "y", "timestamp": 1764500000}]}
]}''';
      final e = parseDataExport(json);
      expect(e.map((x) => x.url), ['https://www.instagram.com/reel/B/', 'https://www.instagram.com/reel/A/']);
      expect(e.first.kind, FindKind.like);
      expect(e.first.date!.year, 2025);
    });

    test('base : ajout des N plus récents, doublons ignorés, association', () {
      final db = FloDatabase.inMemory();
      final entries = [for (var i = 0; i < 5; i++) FindEntry(url: 'https://vm.tiktok.com/$i/', kind: FindKind.like, date: DateTime(2026, 1, i + 1))];
      expect(db.addFinds(entries.take(3)), 3);
      expect(db.addFinds(entries), 2);
      final id = db.insertTrack(path: '/a.mp3', title: 'A');
      final f = db.finds().first;
      expect(f.url, 'https://vm.tiktok.com/4/');
      db.linkFind(f.id, id);
      expect(db.finds().first.found, isTrue);
      db.deleteTrack(id);
      expect(db.finds().first.found, isFalse, reason: 'supprimer le titre remet le lien « à trouver »');
      db.dispose();
    });
  });

  group('Association automatique des liens « À trouver »', () {
    Track t(int id, String title, String artist) => Track(id: id, path: '/$id', title: title, artist: artist, addedAt: DateTime(2026));
    final tracks = [t(1, 'Nuit Bleue', 'Lune Rouge'), t(2, 'Nuit Bleue (Slowed)', 'Lune Rouge'), t(3, 'Ambre', 'Sora'), t(4, 'Ambre', 'Autre')];

    test('« Titre — Artiste » et « Artiste - Titre »', () {
      expect(matchFindToTrack('Nuit bleue — Lune Rouge', tracks)?.id, 1);
      expect(matchFindToTrack('Lune Rouge - Nuit Bleue', tracks)?.id, 1);
      expect(matchFindToTrack('Ambre — Sora', tracks)?.id, 3);
    });

    test('ambigu ou absent : pas d\'association', () {
      expect(matchFindToTrack('Ambre', tracks), isNull, reason: 'deux artistes');
      expect(matchFindToTrack('Inconnu — X', tracks), isNull);
      expect(matchFindToTrack(null, tracks), isNull);
      expect(matchFindToTrack('Nuit Bleue (Official Audio)', tracks)?.id, 1, reason: 'le slowed reste une variante distincte');
    });

    test('à l\'import, les liens notés sont retrouvés', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await Settings.load();
      final root = Directory.systemTemp.createTempSync('flo_link');
      final lib = Library(FloDatabase.inMemory(), FloPaths.forTest(root), s);
      lib.addFinds([const FindEntry(url: 'https://vm.tiktok.com/A/', kind: FindKind.shared, title: 'chanson test — Le Groupe')]);
      final f = File('${root.path}/Le Groupe - Chanson Test.mp3')..writeAsStringSync('x');
      final p = await lib.importPaths([f.path], mode: ImportMode.reference);
      expect(p.linkedFinds, 1);
      expect(lib.finds.single.found, isTrue);
      root.deleteSync(recursive: true);
    });
  });

  group('Particularités TikTok', () {
    test('versions communautaires distinctes de l\'original', () {
      expect(Duplicates.classify('Lune (Bass Boosted)'), VariantKind.bassBoosted);
      expect(Duplicates.classify('Lune - ultra slowed'), VariantKind.ultraSlowed);
      expect(Duplicates.classify('Lune (slowed + reverb)'), VariantKind.slowed);
      expect(Duplicates.classify('Lune sped up'), VariantKind.spedUp);
      expect(Duplicates.classify('Lune 8D Audio'), VariantKind.eightD);
      Track t(int id, String title) => Track(id: id, path: '/$id', title: title, artist: 'X', durationMs: 180000, addedAt: DateTime(2026));
      final groups = Duplicates.find([t(1, 'Lune'), t(2, 'Lune (Bass Boosted)'), t(3, 'Lune (Ultra Slowed)'), t(4, 'Lune (Slowed)'), t(5, 'Lune')]);
      expect(groups.single.tracks.map((e) => e.id).toSet(), {1, 5}, reason: 'seul le vrai doublon de l\'original est regroupé');
      final lib = [t(1, 'Lune'), t(2, 'Lune (Bass Boosted)')];
      expect(matchFindToTrack('Lune bass boosted', lib)?.id, 2);
      expect(matchFindToTrack('Lune', lib)?.id, 1);
    });

    test('titre lu dans les liens de sons, sons originaux ignorés', () {
      expect(tiktokSoundTitle('https://www.tiktok.com/music/Blinding-Lights-6789012345678901234'), 'Blinding Lights');
      expect(tiktokSoundTitle('https://www.tiktok.com/music/son-original-7123456789012345678'), isNull);
      expect(tiktokSoundTitle('https://www.tiktok.com/@a/video/123'), isNull);
    });

    test('un même son = une seule entrée ; paramètres de suivi retirés', () {
      expect(canonicalUrl('https://www.tiktok.com/music/Blinding-Lights-6789012345678901234?lang=fr'),
          'https://www.tiktok.com/music/6789012345678901234');
      expect(canonicalUrl('https://vm.tiktok.com/ZMabc/?is_from_webapp=1'), 'https://vm.tiktok.com/ZMabc/');
      expect(canonicalUrl('https://www.youtube.com/watch?v=abc&t=10'), 'https://www.youtube.com/watch?v=abc');
    });

    test('son favori déjà dans la bibliothèque : trouvé tout de suite, sans doublon', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await Settings.load();
      final root = Directory.systemTemp.createTempSync('flo_tt');
      final db = FloDatabase.inMemory();
      final f = File('${root.path}/a.mp3')..writeAsStringSync('x');
      db.insertTrack(path: f.path, title: 'Blinding Lights', artist: 'The Weeknd');
      final lib = Library(db, FloPaths.forTest(root), s);
      final n = lib.addFinds(const [
        FindEntry(url: 'https://www.tiktok.com/music/Blinding-Lights-6789012345678901234', kind: FindKind.sound),
        FindEntry(url: 'https://www.tiktok.com/music/Blinding-Lights-6789012345678901234?x=1', kind: FindKind.sound),
        FindEntry(url: 'https://www.tiktok.com/music/Blinding-Lights-Slowed-7000000000000000001', kind: FindKind.sound),
      ]);
      expect(n, 2, reason: 'le même son en double est ignoré ; la version slowed est gardée');
      final original = lib.finds.firstWhere((x) => x.url.endsWith('6789012345678901234'));
      expect(original.found, isTrue);
      final slowed = lib.finds.firstWhere((x) => x.url.endsWith('7000000000000000001'));
      expect(slowed.found, isFalse, reason: 'le slowed n\'est pas l\'original');
      lib.setFindExternal(slowed, 'applemusic:42|Blinding Lights (Slowed) — X');
      final again = lib.finds.firstWhere((x) => x.id == slowed.id);
      expect(again.found, isTrue);
      expect(again.externalId, '42');
      expect(again.externalLabel, 'Blinding Lights (Slowed) — X');
      root.deleteSync(recursive: true);
    });
  });

  group('Espace de stockage', () {
    ImportPlan plan({required Map<String, int> sizes, int used = 0, int? limit, int? free}) =>
        ImportPlan(files: sizes.keys.toList(), toCopy: sizes, alreadyKnown: 0, libraryUsed: used, limitBytes: limit, deviceFree: free);

    test('verdicts et budget', () {
      expect(plan(sizes: {'a': gb}, used: 8 * gb, limit: 10 * gb, free: 50 * gb).verdict, StorageVerdict.ok);
      expect(plan(sizes: {'a': 3 * gb}, used: 8 * gb, limit: 10 * gb, free: 50 * gb).verdict, StorageVerdict.overLimit);
      expect(plan(sizes: {'a': 3 * gb}, limit: null, free: 3 * gb).verdict, StorageVerdict.overDevice, reason: 'garde 1 Go libre');
      expect(plan(sizes: {'a': 3 * gb}, used: 2 * gb, limit: 10 * gb, free: 5 * gb).budget, 4 * gb);
    });

    test('importer ce qui tient : ordre conservé, sans dépasser', () {
      final p = plan(sizes: {'a': gb, 'b': 3 * gb, 'c': gb}, used: 8 * gb, limit: 10 * gb, free: 100 * gb);
      expect(p.fitting(), ['a', 'c']);
    });

    late Directory root;
    late Library library;
    late Settings settings;
    setUp(() async {
      SharedPreferences.setMockInitialValues({'importMode': 'copy'});
      settings = await Settings.load();
      root = Directory.systemTemp.createTempSync('flo_storage');
      library = Library(FloDatabase.inMemory(), FloPaths.forTest(root), settings);
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('limite par défaut : 10 Go, réglable, 0 = illimitée', () {
      expect(library.storageLimitBytes, 10 * gb);
      settings.storageLimitGb = 0;
      expect(library.storageLimitBytes, isNull);
    });

    test('plan d\'import : tailles réelles et fichiers déjà présents', () async {
      final src = Directory('${root.path}/src')..createSync();
      File('${src.path}/a.mp3').writeAsBytesSync(List.filled(3000, 1));
      File('${src.path}/b.mp3').writeAsBytesSync(List.filled(5000, 1));
      File('${src.path}/notes.txt').writeAsStringSync('x');
      final p = await library.planImport([src.path]);
      expect(p.files.length, 2);
      expect(p.bytesToCopy, 8000);
      await library.importPaths([src.path]);
      expect(library.libraryUsedBytes, 8000);
      final again = await library.planImport([src.path]);
      expect(again.files, isEmpty);
      expect(again.alreadyKnown, 2);
    });

    test('import bloqué au-delà de la limite (garde-fou interne)', () async {
      SharedPreferences.setMockInitialValues({'importMode': 'copy', 'storageLimitGb': 1});
      settings = await Settings.load();
      library = Library(FloDatabase.inMemory(), FloPaths.forTest(root), settings);
      final src = Directory('${root.path}/big')..createSync();
      final f = File('${src.path}/huge.mp3');
      // Fichier creux : 1,5 Go déclarés, presque rien sur le disque.
      final raf = f.openSync(mode: FileMode.write)..setPositionSync(1536 * 1024 * 1024)..writeByteSync(0);
      raf.closeSync();
      File('${src.path}/small.mp3').writeAsBytesSync(List.filled(100, 1));
      final p = await library.importPaths([src.path]);
      expect(p.added, 1);
      expect(p.failures.single, contains('limite'));
    });

    test('supprimer le fichier : effacé du disque et de la bibliothèque', () async {
      final f = File('${root.path}/x.mp3')..writeAsStringSync('x');
      File('${root.path}/x.lrc').writeAsStringSync('[00:01]x');
      await library.importPaths([f.path], mode: ImportMode.reference);
      expect(library.tracks.length, 1);
      final failures = library.deleteFiles(library.tracks);
      expect(failures, isEmpty);
      expect(f.existsSync(), isFalse);
      expect(File('${root.path}/x.lrc').existsSync(), isFalse);
      expect(library.tracks, isEmpty);
    });
  });
}
