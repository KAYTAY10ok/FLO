import 'dart:io';
import 'dart:typed_data';

import 'package:flo/core/database.dart';
import 'package:flo/core/duplicates.dart';
import 'package:flo/core/lyrics.dart';
import 'package:flo/core/models.dart';
import 'package:flo/core/palette.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/player/audio_filters.dart';
import 'package:flo/player/crossfade.dart';
import 'package:flo/core/settings.dart';
import 'package:flutter_test/flutter_test.dart';

Track t(int id, String title, {String artist = 'Artiste', int ms = 200000, String format = 'mp3', int? bitrate}) =>
    Track(id: id, path: '/m/$id.$format', title: title, artist: artist, durationMs: ms, addedAt: DateTime(2026), format: format, bitrate: bitrate);

void main() {
  group('Crossfade', () {
    test('puissance constante : out² + in² = 1', () {
      for (var x = 0.0; x <= 1.0; x += 0.1) {
        final o = Crossfade.outGain(x), i = Crossfade.inGain(x);
        expect(o * o + i * i, closeTo(1, 1e-9));
      }
      expect(Crossfade.outGain(0), 1);
      expect(Crossfade.inGain(1), closeTo(1, 1e-9));
    });

    test('marge anti-saturation : somme des amplitudes ≤ 1,1', () {
      for (var x = 0.0; x <= 1.0; x += 0.05) {
        final (o, i) = Crossfade.safeGains(x);
        expect(o + i, lessThanOrEqualTo(1.1 + 1e-9));
      }
      expect(Crossfade.safeGains(0).$1, 1);
    });

    test('fondu limité au tiers de la piste la plus courte', () {
      expect(Crossfade.effectiveDuration(const Duration(seconds: 12), const Duration(seconds: 30), const Duration(minutes: 3)), const Duration(seconds: 10));
      expect(Crossfade.effectiveDuration(const Duration(seconds: 6), const Duration(minutes: 3), const Duration(minutes: 3)), const Duration(seconds: 6));
      expect(Crossfade.effectiveDuration(Duration.zero, const Duration(minutes: 3), const Duration(minutes: 3)), Duration.zero);
    });

    test('minuterie de sommeil : volume décroissant jusqu\'à 0', () {
      const fade = Duration(seconds: 30);
      expect(Crossfade.sleepFade(const Duration(minutes: 5), fade), 1);
      final mid = Crossfade.sleepFade(const Duration(seconds: 15), fade);
      expect(mid, inExclusiveRange(0, 1));
      expect(Crossfade.sleepFade(const Duration(seconds: 5), fade), lessThan(mid));
      expect(Crossfade.sleepFade(Duration.zero, fade), 0);
    });
  });

  group('Paroles', () {
    test('LRC horodaté, multi-tags et décalage', () {
      final l = Lyrics.parse('[ti:Test]\n[offset:500]\n[00:01.00]Un\n[00:05.50][00:10.00]Refrain\n[00:03.2]Deux')!;
      expect(l.synced, isTrue);
      expect(l.lines.map((e) => e.text), ['Un', 'Deux', 'Refrain', 'Refrain']);
      expect(l.lines.first.time, const Duration(milliseconds: 500));
      expect(l.indexAt(Duration.zero), -1);
      expect(l.indexAt(const Duration(seconds: 3)), 1);
      expect(l.indexAt(const Duration(minutes: 1)), 3);
    });

    test('texte brut', () {
      final l = Lyrics.parse('\nLigne 1\nLigne 2\n\n')!;
      expect(l.synced, isFalse);
      expect(l.lines.length, 2);
      expect(Lyrics.parse('   '), isNull);
    });
  });

  group('Doublons', () {
    test('normalisation des titres', () {
      expect(Duplicates.normalizeTitle('Héros (feat. X) [Official Audio]'), 'heros');
      expect(Duplicates.normalizeTitle('Song - 2011 Remastered'), 'song');
      expect(Duplicates.normalizeArtist('Ana & Bob'), 'ana');
    });

    test('classement des variantes', () {
      expect(Duplicates.classify('Song (Slowed + Reverb)'), VariantKind.slowed);
      expect(Duplicates.classify('Song (Remix)'), VariantKind.remix);
      expect(Duplicates.classify('Song (Live)'), VariantKind.live);
      expect(Duplicates.classify('Song'), VariantKind.original);
    });

    test('regroupe les versions équivalentes, garde le remix à part, choisit la meilleure', () {
      final tracks = [
        t(1, 'Nuit Bleue', ms: 204000, bitrate: 128000),
        t(2, 'Nuit bleue (Official Audio)', ms: 205500, format: 'flac'),
        t(3, 'Nuit Bleue (Slowed)', ms: 250000),
        t(4, 'Nuit Bleue', ms: 24000), // extrait trop court : grappe séparée
        t(5, 'Autre chanson'),
      ];
      final groups = Duplicates.find(tracks);
      expect(groups.length, 1);
      expect(groups.single.tracks.map((e) => e.id).toSet(), {1, 2});
      expect(groups.single.preferred.id, 2); // FLAC
    });
  });

  test('Palette : couleur dominante et vibrante', () {
    final px = Uint8List(4 * 100);
    for (var i = 0; i < 100; i++) {
      final red = i < 30;
      px[i * 4] = red ? 230 : 20;
      px[i * 4 + 1] = red ? 40 : 20;
      px[i * 4 + 2] = red ? 40 : 30;
      px[i * 4 + 3] = 255;
    }
    final p = Palette.fromRgba(px);
    expect((p.dominant >> 16) & 0xFF, lessThan(40)); // fond sombre dominant
    expect((p.vibrant >> 16) & 0xFF, greaterThan(200)); // rouge saturé
    expect(p.isDark, isTrue);
  });

  test('Filtres audio : seulement l\'égaliseur (présent partout) ; protection par le volume', () {
    expect(AudioFilters.build(eq: EqPreset.flat), '');
    final f = AudioFilters.build(eq: EqPreset.bass);
    expect(f, contains('equalizer=f=60'));
    // Filtres absents des bibliothèques audio Windows / iPhone : jamais demandés.
    expect(f, isNot(contains('dynaudnorm')));
    expect(f, isNot(contains('alimiter')));
    // Basses +6 dB : volume réduit d'autant (≈ 0,5) quand la protection est active.
    expect(AudioFilters.headroom(eq: EqPreset.bass, limiter: true), closeTo(0.501, 0.001));
    expect(AudioFilters.headroom(eq: EqPreset.bass, limiter: false), 1);
    expect(AudioFilters.headroom(eq: EqPreset.night, limiter: true), closeTo(0.891, 0.001), reason: 'gain max +1 dB');
    expect(AudioFilters.headroom(eq: EqPreset.flat, limiter: true), 1);
  });

  group('Base de données', () {
    late FloDatabase db;
    setUp(() => db = FloDatabase.inMemory());
    tearDown(() => db.dispose());

    test('insertion, recherche plein texte sans accents, favoris', () {
      final a = db.insertTrack(path: '/a.mp3', title: 'Été indien', artist: 'Joe Dassin', album: 'Le Jardin', durationMs: 1000);
      db.insertTrack(path: '/b.mp3', title: 'Autre', artist: 'Personne');
      expect(db.insertTrack(path: '/a.mp3', title: 'doublon'), a); // chemin unique
      expect(db.allTracks().length, 2);
      expect(db.searchTrackIds('ete'), [a]);
      expect(db.searchTrackIds('dass'), [a]);
      expect(db.searchTrackIds('jardin indien'), [a]);
      expect(db.searchTrackIds('"*'), isEmpty);
      db.setFavorite(a, true);
      expect(db.trackById(a)!.favorite, isTrue);
      db.updateTrackInfo(a, title: 'Summer', artist: 'Joe', album: '', genre: 'Pop');
      expect(db.searchTrackIds('summer'), [a]);
      expect(db.searchTrackIds('indien'), isEmpty);
    });

    test('playlists, ordre, corbeille', () {
      final a = db.insertTrack(path: '/a', title: 'A');
      final b = db.insertTrack(path: '/b', title: 'B');
      final p = db.createPlaylist('Route', trackIds: [b, a, b]);
      expect(db.playlists().single.trackIds, [b, a, b]);
      db.trashPlaylist(p);
      expect(db.playlists(), isEmpty);
      expect(db.playlists(trash: true).single.name, 'Route');
      db.restorePlaylist(p);
      expect(db.playlists().single.id, p);
      db.deleteTrack(a);
      expect(db.playlists().single.trackIds, [b, b]);
    });

    test('historique et statistiques', () {
      final a = db.insertTrack(path: '/a', title: 'A', artist: 'X');
      db.recordPlay(a, const Duration(minutes: 3), keepHistory: true);
      db.recordPlay(a, const Duration(minutes: 2), keepHistory: false);
      final track = db.trackById(a)!;
      expect(track.playCount, 2);
      final s = db.stats({a: track});
      expect(s.playCount, 1);
      expect(s.totalListened, const Duration(minutes: 3));
      expect(s.topArtists.single, ('X', 1));
      expect(s.byDay.last, 3);
    });
  });

  test('Chemins : dossier Documents encodé en relatif', () {
    final root = Directory.systemTemp.createTempSync('flo');
    final paths = FloPaths.forTest(root);
    final inside = '${paths.musicDir.path}${Platform.pathSeparator}song.mp3';
    final enc = paths.encode(inside);
    expect(enc, startsWith('doc:'));
    expect(paths.resolve(enc), inside);
    expect(paths.encode('/ailleurs/x.mp3'), '/ailleurs/x.mp3');
    root.deleteSync(recursive: true);
  });
}
