import 'dart:io';

import 'package:flo/core/database.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/models.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/core/smart_rules.dart';
import 'package:flo/player/audio_filters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track t(int id, {String title = 'T', String artist = 'A', String genre = '', int plays = 0, bool fav = false, int min = 3, DateTime? added, DateTime? last}) => Track(
      id: id,
      path: '/m/$id.mp3',
      title: title,
      artist: artist,
      genre: genre,
      playCount: plays,
      favorite: fav,
      durationMs: min * 60000,
      addedAt: added ?? DateTime(2026, 11, 1),
      lastPlayedAt: last,
    );

void main() {
  final now = DateTime(2026, 11, 30);

  group('Listes intelligentes', () {
    final tracks = [
      t(1, title: 'Alpha', artist: 'Daft Punk', genre: 'Electro', plays: 12, fav: true, min: 5, added: DateTime(2026, 11, 28)),
      t(2, title: 'Beta', artist: 'Punkers', genre: 'Rock', plays: 0, min: 2),
      t(3, title: 'Gamma', artist: 'Daft Punk', genre: 'electro', plays: 3, min: 8, last: DateTime(2026, 6, 1)),
      t(4, title: 'Delta', artist: 'Other', genre: 'Jazz', plays: 7, min: 4, last: DateTime(2026, 11, 29)),
    ];

    test('critères combinés (ET)', () {
      const r = SmartRules(genre: 'Electro', minPlays: 1, sort: SmartSort.title);
      expect(r.apply(tracks, now: now).map((e) => e.id), [1, 3]);
      const fav = SmartRules(favoritesOnly: true);
      expect(fav.apply(tracks, now: now).map((e) => e.id), [1]);
      const artist = SmartRules(artist: 'punk', sort: SmartSort.title);
      expect(artist.apply(tracks, now: now).map((e) => e.id), [1, 2, 3]);
    });

    test('dates, durée, tri et limite', () {
      expect(const SmartRules(addedWithinDays: 7).apply(tracks, now: now).map((e) => e.id), [1]);
      expect(const SmartRules(notPlayedForDays: 30, sort: SmartSort.title).apply(tracks, now: now).map((e) => e.id), [1, 2, 3]);
      expect(const SmartRules(minMinutes: 4, maxMinutes: 6, sort: SmartSort.title).apply(tracks, now: now).map((e) => e.id), [1, 4]);
      expect(const SmartRules(sort: SmartSort.plays, limit: 2).apply(tracks, now: now).map((e) => e.id), [1, 4]);
    });

    test('sérialisation aller-retour', () {
      const r = SmartRules(genre: 'Rock', favoritesOnly: true, maxPlays: 3, sort: SmartSort.random, limit: 25);
      final back = SmartRules.decode(r.encode());
      expect(back.encode(), r.encode());
      expect(back.sort, SmartSort.random);
      expect(const SmartRules().isEmpty, isTrue);
    });

    test('persistance en base', () {
      final db = FloDatabase.inMemory();
      final id = db.createSmartPlaylist('Électro', const SmartRules(genre: 'Electro'));
      db.updateSmartPlaylist(id, 'Électro favoris', const SmartRules(genre: 'Electro', favoritesOnly: true));
      final sp = db.smartPlaylists().single;
      expect(sp.name, 'Électro favoris');
      expect(sp.rules.favoritesOnly, isTrue);
      db.deleteSmartPlaylist(id);
      expect(db.smartPlaylists(), isEmpty);
      db.dispose();
    });
  });

  test('Égaliseur personnalisé', () {
    final f = AudioFilters.build(eq: EqPreset.custom, normalize: false, limiter: false, custom: [3, 0, -2.5, 0, 6]);
    expect(f, contains('equalizer=f=60:t=o:w=1.5:g=3.0'));
    expect(f, contains('equalizer=f=910:t=o:w=1.5:g=-2.5'));
    expect(f, isNot(contains('f=230')));
  });

  group('Bibliothèque', () {
    late Directory root;
    late Library library;
    late Settings settings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      root = Directory.systemTemp.createTempSync('flo_feat');
      final db = FloDatabase.inMemory();
      Directory('${root.path}/music').createSync();
      for (var i = 1; i <= 3; i++) {
        final f = File('${root.path}/music/s$i.mp3')..writeAsStringSync('x');
        db.insertTrack(path: f.path, title: 'Song $i', artist: 'Band', album: 'Live', durationMs: 120000);
      }
      library = Library(db, FloPaths.forTest(root), settings);
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('égaliseur personnalisé : bornes et réinitialisation', () async {
      settings.customEq = [20, -20, 1, 2, 3];
      expect(settings.customEq, [12, -12, 1, 2, 3]);
      await settings.resetSection('audio');
      expect(settings.customEq, [0, 0, 0, 0, 0]);
    });

    test('M3U : export puis réimport (chemins relatifs et absolus, manquants)', () async {
      final ids = library.tracks.map((t) => t.id).toList();
      final pl = library.createPlaylist('Route', ids);
      final m3u = library.exportM3u(pl);
      expect(m3u, startsWith('#EXTM3U'));
      expect(m3u, contains('#EXTINF:120,Band - Song 1'));

      final content = '#EXTM3U\n#PLAYLIST:Copie\nmusic/s2.mp3\n${root.path}/music/s1.mp3\nmusic/absent.mp3\n';
      final (id, found, missing) = await library.importM3u(content, baseDir: root.path, name: 'x');
      expect(found, 2);
      expect(missing, 1);
      final copy = library.playlist(id)!;
      expect(copy.name, 'Copie');
      expect(library.resolve(copy.trackIds).map((t) => t.title), ['Song 2', 'Song 1']);
    });

    test('M3U : un fichier inconnu mais présent est importé', () async {
      File('${root.path}/music/nouveau.mp3').writeAsStringSync('x');
      final (id, found, _) = await library.importM3u('nouveau.mp3\n', baseDir: '${root.path}/music', name: 'Neuf');
      expect(found, 1);
      expect(library.resolve(library.playlist(id)!.trackIds).single.title, 'nouveau');
    });

    test('exclure un album entier d\'AutoRemix', () {
      final album = library.albums.single;
      library.setAlbumExcludedFromRemix(album, true);
      expect(library.tracks.every((t) => t.excludedFromRemix), isTrue);
      library.setAlbumExcludedFromRemix(library.albums.single, false);
      expect(library.tracks.any((t) => t.excludedFromRemix), isFalse);
    });

    test('sauvegarde : les listes intelligentes sont incluses', () async {
      library.createSmartPlaylist('Longs', const SmartRules(minMinutes: 1));
      final json = library.exportJson();
      library.deleteSmartPlaylist(library.customSmartPlaylists.single.id);
      await library.importJson(json);
      expect(library.customSmartPlaylists.single.name, 'Longs');
      expect(library.evaluateSmart(library.customSmartPlaylists.single.rules).length, 3);
    });
  });
}
