import 'dart:async';
import 'dart:io';

import 'package:flo/core/database.dart';
import 'package:flo/core/downloader.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/analysis/audio_analysis.dart';
import 'package:flo/player/crossfade.dart';
import 'package:flo/player/transition.dart';
import 'package:flo/player/deck.dart';
import 'package:flo/player/play_queue.dart';
import 'package:flo/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Platine factice : enregistre les appels, positions pilotées par le test.
class FakeDeck implements Deck {
  static final all = <FakeDeck>[];
  FakeDeck() {
    all.add(this);
  }

  String? path;
  int opens = 0;
  @override
  bool playing = false;
  double volume = 1;
  final volumes = <double>[];
  String filters = '';
  @override
  Duration position = Duration.zero;
  @override
  Duration duration = Duration.zero;

  final _pos = StreamController<Duration>.broadcast(sync: true);
  final _dur = StreamController<Duration>.broadcast(sync: true);
  final _done = StreamController<bool>.broadcast(sync: true);
  final _err = StreamController<String>.broadcast(sync: true);

  void emit(Duration p) {
    position = p;
    _pos.add(p);
  }

  void complete() => _done.add(true);
  void fail(String e) => _err.add(e);

  @override
  Future<void> open(String p, {bool play = false}) async {
    path = p;
    opens++;
    playing = play;
    position = Duration.zero;
  }

  bool normalize = false;
  @override
  Future<void> setNormalize(bool on) async => normalize = on;

  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> stop() async {
    playing = false;
  }

  @override
  Future<void> seek(Duration p) async => position = p;
  @override
  Future<void> setVolume(double v) async {
    volume = v;
    volumes.add(v);
  }

  @override
  Future<void> setFilters(String f) async => filters = f;
  double rate = 1;
  final rates = <double>[];
  @override
  Future<void> setRate(double r) async {
    rate = r;
    rates.add(r);
  }
  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration> get durationStream => _dur.stream;
  @override
  Stream<bool> get completedStream => _done.stream;
  @override
  Stream<String> get errorStream => _err.stream;
  @override
  Future<void> dispose() async {}
}

void main() {
  late Directory root;
  late Settings settings;
  late Library library;
  late PlayerController player;

  Future<PlayerController> makePlayer() async {
    final p = PlayerController(library: library, settings: settings, deckFactory: FakeDeck.new, tick: const Duration(milliseconds: 5));
    return p;
  }

  setUp(() async {
    FakeDeck.all.clear();
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
    root = Directory.systemTemp.createTempSync('flo_player');
    final paths = FloPaths.forTest(root);
    final db = FloDatabase.inMemory();
    for (var i = 1; i <= 4; i++) {
      final f = File('${root.path}/t$i.mp3')..writeAsStringSync('x');
      db.insertTrack(path: f.path, title: 'Titre $i', artist: i.isEven ? 'Pair' : 'Impair', genre: 'Pop', durationMs: 100000);
    }
    library = Library(db, paths, settings);
    player = await makePlayer();
  });

  tearDown(() {
    player.dispose();
    root.deleteSync(recursive: true);
  });

  test('lecture d\'une liste puis passage automatique (mode Original, sans blanc)', () async {
    settings.remixMode = RemixMode.original;
    await player.playTracks(library.tracks);
    expect(player.current!.title, 'Titre 1');
    expect(player.playing, isTrue);
    final first = FakeDeck.all[0];
    expect(first.path, endsWith('t1.mp3'));

    // À 10 s de la fin, le titre suivant est préchargé sur l'autre platine.
    first.emit(const Duration(seconds: 91));
    await pumpEventQueue();
    final second = FakeDeck.all[1];
    expect(second.path, endsWith('t2.mp3'));
    expect(second.playing, isFalse);

    first.complete();
    await pumpEventQueue();
    expect(player.current!.title, 'Titre 2');
    expect(second.playing, isTrue);
    expect(second.opens, 1, reason: 'pas de réouverture : bascule instantanée');
    expect(first.playing, isFalse);
  });

  test('son en ligne : lien manquant puis expiré, relu sur sa page et lecture reprise', () async {
    final db = library.db;
    final id = db.insertTrack(path: '${Library.cloudPrefix}tiktok:42', title: 'Son TikTok', durationMs: 30000);
    db.upsertCloud(id, platform: 'tiktok', remoteId: '42', pageUrl: 'https://www.tiktok.com/music/son-42');
    library.reload();
    var refreshes = 0;
    player.refreshSource = (t) async {
      refreshes++;
      db.upsertCloud(t.id, platform: 'tiktok', remoteId: '42', url: 'https://sf/son-42-v$refreshes.mp3');
      library.reload();
      return true;
    };
    await player.playTracks([library.byId(id)!]);
    final deck = FakeDeck.all[0];
    expect(deck.path, 'https://sf/son-42-v1.mp3', reason: 'lien manquant : relu avant la lecture');
    expect(player.playing, isTrue);

    deck.emit(const Duration(seconds: 12));
    deck.fail('HTTP 403');
    await pumpEventQueue(times: 20);
    expect(refreshes, 2);
    expect(deck.path, 'https://sf/son-42-v2.mp3', reason: 'lien expiré : relu puis reprise');
    expect(deck.position, const Duration(seconds: 12));
    expect(player.lastError, isNull);

    // Une seule nouvelle tentative par son : ensuite l'erreur est affichée.
    deck.fail('HTTP 403');
    await pumpEventQueue(times: 20);
    expect(refreshes, 2);
    expect(player.lastError, 'HTTP 403');
  });

  test('son en ligne : affiché aussitôt, audio préparé (cache) puis joué ; échec expliqué', () async {
    final db = library.db;
    final id = db.insertTrack(path: '${Library.cloudPrefix}tiktok:77', title: 'Son préparé', durationMs: 30000);
    db.upsertCloud(id, platform: 'tiktok', remoteId: '77', url: 'https://sf/77.mp3');
    library.reload();
    final cache = File('${library.cloudCacheBase(library.byId(id)!)!}.mp3');
    var seenLoading = false;
    player.addListener(() {
      if (player.loading && player.current?.id == id) seenLoading = true;
    });
    player.prepareSource = (t) async {
      cache.parent.createSync(recursive: true);
      cache.writeAsBytesSync(List.filled(2048, 1));
      return cache.path;
    };
    await player.playTracks([library.byId(id)!]);
    expect(seenLoading, isTrue, reason: 'titre affiché pendant la préparation');
    expect(FakeDeck.all[0].path, cache.path, reason: 'le fichier vérifié, pas le lien');
    expect(player.playing, isTrue);

    final id2 = db.insertTrack(path: '${Library.cloudPrefix}tiktok:78', title: 'Son refusé', durationMs: 30000);
    db.upsertCloud(id2, platform: 'tiktok', remoteId: '78', url: 'https://sf/78.mp3');
    library.reload();
    player.prepareSource = (t) async => throw DownloadException('Son illisible depuis TikTok (HTTP 403)');
    await player.playTracks([library.byId(id2)!]);
    expect(player.lastError, '« Son refusé » : Son illisible depuis TikTok (HTTP 403)');
    expect(player.playing, isFalse);
    expect(player.current?.title, 'Son refusé');
  });

  test('AutoRemix Smooth : fondu enchaîné à puissance constante', () async {
    settings.remixMode = RemixMode.smooth;
    settings.crossfadeSeconds = 1;
    await player.playTracks(library.tracks);
    final a = FakeDeck.all[0], b = FakeDeck.all[1];
    a.emit(const Duration(seconds: 95));
    await pumpEventQueue();
    expect(b.path, endsWith('t2.mp3'));
    a.emit(const Duration(milliseconds: 99100));
    await pumpEventQueue();
    expect(player.isCrossfading, isTrue);
    expect(player.current!.title, 'Titre 2');
    expect(b.playing, isTrue);
    expect(a.playing, isTrue, reason: 'les deux pistes jouent pendant le fondu');

    // Pendant tout le fondu : jamais de saturation (sortie + entrée ≤ 1,1).
    var maxSum = 0.0;
    var samples = 0;
    final end = DateTime.now().add(const Duration(milliseconds: 1200));
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      if (player.isCrossfading) {
        samples++;
        final sum = a.volume + b.volume;
        if (sum > maxSum) maxSum = sum;
      }
    }
    expect(samples, greaterThan(10));
    expect(maxSum, lessThanOrEqualTo(1.1 + 1e-6));
    expect(maxSum, greaterThan(1.0), reason: 'puissance constante : pas de creux au milieu');
    expect(player.isCrossfading, isFalse);
    expect(a.playing, isFalse);
    expect(b.volume, closeTo(1, 1e-9));
  });

  test('titre exclu d\'AutoRemix : pas de fondu', () async {
    settings.remixMode = RemixMode.smooth;
    settings.crossfadeSeconds = 5;
    library.setExcludedFromRemix(library.tracks[1], true);
    await player.playTracks(library.tracks);
    FakeDeck.all[0].emit(const Duration(seconds: 97));
    await pumpEventQueue();
    expect(player.isCrossfading, isFalse);
  });

  test('compteur d\'écoutes après 30 s, et Suivant/Précédent', () async {
    await player.playTracks(library.tracks);
    final a = FakeDeck.all[0];
    for (var s = 1; s <= 35; s++) {
      a.emit(Duration(seconds: s));
    }
    await player.next();
    expect(library.byId(library.tracks.first.id)!.playCount, 1);
    expect(player.current!.title, 'Titre 2');
    await player.previous(); // position < 3 s → titre précédent
    expect(player.current!.title, 'Titre 1');
  });

  test('minuterie « fin du titre » : pause au lieu d\'enchaîner', () async {
    settings.remixMode = RemixMode.original;
    await player.playTracks(library.tracks);
    player.setSleepMode(SleepMode.endOfTrack);
    FakeDeck.all[0].complete();
    await pumpEventQueue();
    expect(player.playing, isFalse);
    expect(player.current!.title, 'Titre 1');
    expect(player.sleepMode, SleepMode.off);
  });

  test('Smart Queue prolonge la lecture en fin de file', () async {
    settings.remixMode = RemixMode.original;
    await player.playTracks([library.tracks.first]);
    FakeDeck.all[0].complete();
    await pumpEventQueue();
    expect(player.playing, isTrue);
    expect(player.current!.title, isNot('Titre 1'));
    expect(player.queue.length, greaterThan(1));
  });

  test('sans Smart Queue, la lecture s\'arrête en fin de file', () async {
    settings.smartQueue = false;
    settings.remixMode = RemixMode.original;
    await player.playTracks([library.tracks.first]);
    FakeDeck.all[0].complete();
    await pumpEventQueue();
    expect(player.playing, isFalse);
  });

  test('reprise après redémarrage : même file, même position, en pause', () async {
    await player.playTracks(library.tracks, start: 2);
    player.cycleRepeat();
    FakeDeck.all[0].emit(const Duration(seconds: 42));
    await player.pause();

    final again = await makePlayer();
    await again.restore();
    expect(again.current!.title, 'Titre 3');
    expect(again.playing, isFalse);
    expect(again.position.value, const Duration(seconds: 42));
    expect(again.queue.repeat, QueueRepeat.all);
    again.dispose();
  });

  test('fichier introuvable : le titre suivant est joué', () async {
    File(library.paths.resolve(library.tracks[1].path)).deleteSync();
    await player.playTracks(library.tracks, start: 1);
    expect(player.current!.title, 'Titre 3');
  });

  test('AutoRemix DJ : entrante calée sur son premier temps, tempo ajusté, départ sur un temps', () async {
    settings.remixMode = RemixMode.dj;
    final ids = library.tracks.map((t) => t.id).toList();
    TrackAnalysis an(double bpm, int offsetMs) => TrackAnalysis(
          bpm: bpm, bpmConfidence: .9, beatOffset: Duration(milliseconds: offsetMs), key: 0, keyConfidence: 1,
          energy: .7, introEnd: Duration.zero, outroStart: const Duration(seconds: 98), duration: const Duration(seconds: 100),
        );
    player.analysisOf = (id) => id == ids[0] ? an(120, 0) : an(124, 300);
    await player.playTracks(library.tracks);
    final a = FakeDeck.all[0], b = FakeDeck.all[1];
    // 16 temps à 120 BPM = 8 s ; départ sur le temps à 92 s.
    a.emit(const Duration(seconds: 84));
    await pumpEventQueue();
    expect(b.path, endsWith('t2.mp3'));
    expect(b.position, const Duration(milliseconds: 300), reason: 'entrante sur son premier temps');
    expect(b.rate, closeTo(120 / 124, 1e-9));
    a.emit(const Duration(milliseconds: 91400));
    await pumpEventQueue();
    expect(player.isCrossfading, isFalse, reason: 'attend le temps exact');
    await Future<void>.delayed(const Duration(milliseconds: 750));
    expect(player.isCrossfading, isTrue);
    expect(player.lastTransition?.style, TransitionStyle.dj);
    expect(player.current!.title, 'Titre 2');
    await player.next(); // action manuelle : fin du fondu, vitesse normale
    expect(FakeDeck.all.every((d) => !d.playing || d.rate == 1), isTrue);
  });

  test('égaliseur appliqué aux deux platines', () async {
    settings.eqPreset = EqPreset.bass;
    await pumpEventQueue();
    expect(FakeDeck.all.every((d) => d.filters.contains('equalizer')), isTrue);
  });
}
