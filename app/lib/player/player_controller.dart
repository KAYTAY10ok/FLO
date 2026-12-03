import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/library.dart';
import '../core/models.dart';
import '../core/settings.dart';
import 'audio_filters.dart';
import '../analysis/audio_analysis.dart';
import 'crossfade.dart';
import 'deck.dart';
import 'play_queue.dart';
import 'transition.dart';

enum SleepMode { off, timer, endOfTrack, endOfQueue }

/// Contrôleur de lecture : file d'attente, deux platines pour AutoRemix
/// Smooth, minuterie de sommeil, historique et reprise après redémarrage.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.library,
    required this.settings,
    required Deck Function() deckFactory,
    Random? random,
    this.tick = const Duration(milliseconds: 50),
  })  : queue = PlayQueue(random: random),
        _random = random ?? Random() {
    _decks = [deckFactory(), deckFactory()];
    for (var i = 0; i < 2; i++) {
      final d = _decks[i];
      _subs.add(d.positionStream.listen((p) => _onPosition(i, p)));
      _subs.add(d.durationStream.listen((p) => _onDuration(i, p)));
      _subs.add(d.completedStream.listen((c) => _onCompleted(i, c)));
      _subs.add(d.errorStream.listen((e) => _onError(i, e)));
    }
    _filters = _currentFilters();
    _normalize = settings.normalize;
    for (final d in _decks) {
      d.setNormalize(settings.normalize);
    }
    settings.addListener(_onSettings);
    library.addListener(_onLibrary);
  }

  final Library library;
  final Settings settings;
  final PlayQueue queue;

  /// Relit le lien audio d'un son en ligne (absent ou expiré) ; vrai si trouvé.
  Future<bool> Function(Track track)? refreshSource;

  /// Prépare un son en ligne : fichier audio vérifié en cache (chemin), ou
  /// exception avec la raison. Le lecteur joue ce fichier, pas le lien.
  Future<String> Function(Track track)? prepareSource;

  /// Son en ligne en cours de préparation (affiché, pas encore audible).
  bool loading = false;
  final _refreshed = <int>{};
  final Duration tick;
  final Random _random;
  late final List<Deck> _decks;
  final _subs = <StreamSubscription<dynamic>>[];

  int _active = 0;
  Deck get _deck => _decks[_active];
  Deck get _idle => _decks[1 - _active];

  Track? _current;
  int? _preparedId;
  bool _preparing = false;

  Timer? _fadeTimer;
  bool get isCrossfading => _fadeTimer != null;

  bool _playing = false;
  bool get playing => _playing;

  /// Position (notifiée séparément pour ne pas reconstruire toute l'UI).
  final position = ValueNotifier<Duration>(Duration.zero);
  Duration _duration = Duration.zero;
  Duration get duration => _duration > Duration.zero ? _duration : (_current?.duration ?? Duration.zero);

  String? lastError;
  int _skipDepth = 0;

  Duration _listened = Duration.zero;
  Duration _lastPos = Duration.zero;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
  String _filters = '';

  // Minuterie de sommeil
  SleepMode sleepMode = SleepMode.off;
  DateTime? sleepAt;
  static const sleepFadeLength = Duration(seconds: 30);
  double _sleepFactor = 1;

  Track? get current => _current;
  double get volume => settings.volume;
  List<Track> get upcoming => library.resolve(queue.upcoming);

  // ------------------------------------------------------------ Commandes

  Future<void> playTracks(List<Track> tracks, {int start = 0, bool shuffle = false}) async {
    if (tracks.isEmpty) return;
    queue.load(tracks.map((t) => t.id).toList(), startIndex: start, shuffle: shuffle);
    await _startCurrent(play: true);
  }

  Future<void> playTrack(Track t, {List<Track>? context}) async {
    final list = context ?? [t];
    final i = list.indexWhere((x) => x.id == t.id);
    await playTracks(list, start: i < 0 ? 0 : i, shuffle: queue.shuffle && context != null);
    if (queue.shuffle && queue.current != t.id) {
      // En mode aléatoire, le titre choisi joue en premier.
      queue.load(list.map((x) => x.id).toList(), startIndex: i < 0 ? 0 : i, shuffle: true);
      await _startCurrent(play: true);
    }
  }

  Future<void> togglePlay() => _playing ? pause() : play();

  Future<void> play() async {
    if (_current == null) {
      if (queue.isEmpty && library.tracks.isNotEmpty) {
        await playTracks(library.tracks, shuffle: true);
      } else if (!queue.isEmpty) {
        await _startCurrent(play: true);
      }
      return;
    }
    await _deck.play();
    _playing = true;
    notifyListeners();
  }

  Future<void> pause() async {
    _finishFadeNow();
    _startTimer?.cancel();
    _startTimer = null;
    await _deck.pause();
    _playing = false;
    _saveState(force: true);
    notifyListeners();
  }

  Future<void> next() async {
    _recordListen();
    var id = queue.next(auto: false);
    id ??= _extendWithSmartQueue() ? queue.next(auto: false) : null;
    if (id == null) {
      await pause();
      await seek(Duration.zero);
      return;
    }
    await _startCurrent(play: true);
  }

  /// Au-delà de 3 s, « précédent » revient au début du titre.
  Future<void> previous() async {
    if (position.value > const Duration(seconds: 3) || queue.index == 0 && queue.repeat != QueueRepeat.all) {
      await seek(Duration.zero);
      return;
    }
    _recordListen();
    queue.previous();
    await _startCurrent(play: _playing || _current == null);
  }

  Future<void> seek(Duration to) async {
    _finishFadeNow();
    _startTimer?.cancel();
    _startTimer = null;
    await _deck.seek(to);
    position.value = to;
    _lastPos = to;
  }

  Future<void> setVolume(double v) async {
    settings.volume = v.clamp(0.0, 1.0);
    if (!isCrossfading) await _deck.setVolume(_effectiveVolume);
    notifyListeners();
  }

  void toggleShuffle() {
    queue.setShuffle(!queue.shuffle);
    _invalidatePrepared();
    _saveState(force: true);
    notifyListeners();
  }

  void cycleRepeat() {
    queue.cycleRepeat();
    _invalidatePrepared();
    _saveState(force: true);
    notifyListeners();
  }

  Future<void> jumpTo(int queuePosition) async {
    _recordListen();
    queue.jumpTo(queuePosition);
    await _startCurrent(play: true);
  }

  void playNext(List<Track> tracks) {
    final wasEmpty = queue.isEmpty;
    queue.playNext(tracks.map((t) => t.id).toList());
    _afterQueueEdit(wasEmpty);
  }

  void addToQueue(List<Track> tracks) {
    final wasEmpty = queue.isEmpty;
    queue.addToEnd(tracks.map((t) => t.id).toList());
    _afterQueueEdit(wasEmpty);
  }

  void removeFromQueue(int queuePosition) {
    queue.removeAt(queuePosition);
    _afterQueueEdit(false);
  }

  void moveInQueue(int from, int to) {
    queue.move(from, to);
    _afterQueueEdit(false);
  }

  void clearQueue() {
    queue.clearUpcoming();
    _afterQueueEdit(false);
  }

  void _afterQueueEdit(bool wasEmpty) {
    _invalidatePrepared();
    _saveState(force: true);
    if (wasEmpty && !queue.isEmpty) {
      _startCurrent(play: true);
    }
    notifyListeners();
  }

  // ------------------------------------------------------- Minuterie sommeil

  void setSleepTimer(Duration? d) {
    sleepMode = d == null ? SleepMode.off : SleepMode.timer;
    sleepAt = d == null ? null : DateTime.now().add(d);
    _applySleep();
    notifyListeners();
  }

  void setSleepMode(SleepMode mode) {
    sleepMode = mode;
    if (mode != SleepMode.timer) sleepAt = null;
    _applySleep();
    notifyListeners();
  }

  Duration? get sleepRemaining => sleepAt?.difference(DateTime.now());

  void _applySleep() {
    var f = 1.0;
    if (sleepMode == SleepMode.timer && sleepAt != null) {
      final remaining = sleepAt!.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        sleepMode = SleepMode.off;
        sleepAt = null;
        _sleepFactor = 1;
        pause().then((_) => _deck.setVolume(_effectiveVolume));
        return;
      }
      f = Crossfade.sleepFade(remaining, sleepFadeLength);
    } else if (sleepMode == SleepMode.endOfTrack && _current != null && duration > Duration.zero) {
      f = Crossfade.sleepFade(duration - position.value, const Duration(seconds: 10));
    }
    if ((f - _sleepFactor).abs() > 0.005 || (f == 1 && _sleepFactor != 1)) {
      _sleepFactor = f;
      if (!isCrossfading) _deck.setVolume(_effectiveVolume);
    }
  }

  double get _effectiveVolume =>
      settings.volume * _sleepFactor * AudioFilters.headroom(eq: settings.eqPreset, custom: settings.customEq, limiter: settings.limiter);

  // -------------------------------------------------------------- Interne

  Future<void> _startCurrent({required bool play, Duration? at}) async {
    _finishFadeNow();
    final id = queue.current;
    if (id == null) return;
    var track = library.byId(id);
    if (track != null && library.isCloud(track) && prepareSource != null && library.cachedCloudFile(track) == null) {
      // Son en ligne : affiché tout de suite (mini-lecteur, barre), audio
      // téléchargé et vérifié avant la lecture.
      await _deck.stop();
      _current = track;
      _duration = track.duration;
      position.value = Duration.zero;
      loading = true;
      notifyListeners();
      String? failure;
      try {
        await prepareSource!(track);
      } catch (e) {
        failure = '$e';
      } finally {
        loading = false;
      }
      if (queue.current != id) return; // l'utilisateur est passé à un autre titre
      if (failure != null) {
        lastError = '« ${track.title} » : ${failure.replaceFirst('DownloadException: ', '')}';
        _playing = false;
        notifyListeners();
        return;
      }
      track = library.byId(id);
    }
    if (track != null && library.isCloud(track) && library.playable(track).isEmpty && refreshSource != null) {
      // Son en ligne sans lien audio : on le relit sur sa page TikTok.
      if (await refreshSource!(track)) track = library.byId(id);
    }
    if (track == null || library.playable(track).isEmpty || (!library.isCloud(track) && !library.fileExists(track))) {
      lastError = track == null
          ? 'Titre introuvable'
          : library.isCloud(track)
              ? 'Son en ligne indisponible : « ${track.title} » (actualise le compte TikTok).'
              : 'Fichier introuvable : « ${track.title} » a peut-être été déplacé.';
      notifyListeners();
      if (settings.skipMissing && _skipDepth < queue.length) {
        _skipDepth++;
        try {
          final n = queue.next(auto: false);
          if (n != null && n != id) return await _startCurrent(play: play);
        } finally {
          _skipDepth = 0;
        }
      }
      _playing = false;
      notifyListeners();
      return;
    }
    _current = track;
    _duration = track.duration;
    _listened = Duration.zero;
    _lastPos = at ?? Duration.zero;
    position.value = _lastPos;

    if (_preparedId == id) {
      // Déjà chargé sur l'autre platine : bascule instantanée (sans blanc).
      await _deck.stop();
      _active = 1 - _active;
    } else {
      await _idle.stop();
      await _deck.open(library.playable(track), play: false);
    }
    _preparedId = null;
    _plan = null;
    _planFor = null;
    await _deck.setRate(1);
    await _deck.setFilters(_filters);
    await _deck.setVolume(_effectiveVolume);
    if (at != null && at > Duration.zero) await _deck.seek(at);
    if (play) await _deck.play();
    _playing = play;
    _saveState(force: true);
    notifyListeners();
  }

  void _onPosition(int deck, Duration p) {
    if (deck != _active || _current == null) return;
    position.value = p;
    final delta = p - _lastPos;
    if (delta > Duration.zero && delta < const Duration(seconds: 2) && _playing) _listened += delta;
    _lastPos = p;

    _applySleep();
    _maybePrepareAndFade(p);
    _saveState();
  }

  void _onDuration(int deck, Duration d) {
    if (deck != _active || d <= Duration.zero) return;
    _duration = d;
    final c = _current;
    if (c != null && c.durationMs == 0) library.updateDuration(c.id, d);
    notifyListeners();
  }

  void _onCompleted(int deck, bool completed) {
    if (!completed || deck != _active || isCrossfading || _current == null) return;
    _advanceAuto();
  }

  void _onError(int deck, String e) {
    if (deck != _active) return;
    final t = _current;
    // Son en ligne : le lien a peut-être expiré, on le relit une fois puis on reprend.
    if (t != null && library.isCloud(t) && refreshSource != null && _refreshed.add(t.id)) {
      final at = position.value;
      final wasPlaying = _playing;
      unawaited(() async {
        if (await refreshSource!(t) && _current?.id == t.id) {
          await _startCurrent(play: wasPlaying, at: at);
        } else {
          lastError = e;
          notifyListeners();
        }
      }());
      return;
    }
    lastError = e;
    notifyListeners();
  }

  Future<void> _advanceAuto() async {
    _recordListen();
    if (sleepMode == SleepMode.endOfTrack) {
      sleepMode = SleepMode.off;
      _sleepFactor = 1;
      await pause();
      await _deck.setVolume(_effectiveVolume);
      return;
    }
    var id = queue.next(auto: true);
    if (id == null && sleepMode != SleepMode.endOfQueue && _extendWithSmartQueue()) id = queue.next(auto: true);
    if (id == null) {
      if (sleepMode == SleepMode.endOfQueue) sleepMode = SleepMode.off;
      _playing = false;
      position.value = Duration.zero;
      await _deck.seek(Duration.zero);
      await _deck.pause();
      _saveState(force: true);
      notifyListeners();
      return;
    }
    await _startCurrent(play: true);
  }

  /// Analyse audio d'un titre (fournie par AnalysisService), ou null.
  TrackAnalysis? Function(int trackId)? analysisOf;

  /// Plan du prochain enchaînement (calculé pendant la lecture) et du dernier
  /// effectué, pour l'affichage.
  TransitionPlan? _plan;
  int? _planFor;
  TransitionPlan? lastTransition;
  Timer? _startTimer;
  Timer? _rampTimer;

  TransitionPlan _planFor_(Track cur, Track next) => planTransition(
        mode: settings.remixMode,
        crossfade: Duration(seconds: settings.crossfadeSeconds),
        outgoingDuration: duration,
        incomingDuration: next.duration,
        outgoing: analysisOf?.call(cur.id),
        incoming: analysisOf?.call(next.id),
        excluded: cur.excludedFromRemix || next.excludedFromRemix || cur.id == next.id,
      );

  void _maybePrepareAndFade(Duration p) {
    final cur = _current;
    final total = duration;
    if (cur == null || total <= Duration.zero || isCrossfading) return;
    final nextId = queue.peekNext(auto: true);
    if (nextId == null) return;
    final next = library.byId(nextId);
    if (next == null) return;

    if (_planFor != nextId || _plan == null) {
      _plan = _planFor_(cur, next);
      _planFor = nextId;
    }
    final plan = _plan!;

    // Préchargement 10 s avant le début de l'enchaînement.
    if (p >= plan.startAt - const Duration(seconds: 10) && _preparedId != nextId && !_preparing) {
      _prepare(next, plan);
    }
    if (!plan.crossfades || _preparedId != nextId || !_playing) return;
    final wait = plan.startAt - p;
    if (wait <= Duration.zero) {
      _startCrossfade(next, plan);
    } else if (wait < const Duration(milliseconds: 1500) && _startTimer == null) {
      // Démarrage précis (calé sur le temps en mode DJ) plutôt qu'au prochain relevé de position.
      _startTimer = Timer(wait, () {
        _startTimer = null;
        if (!isCrossfading && _playing && _preparedId == next.id && queue.peekNext(auto: true) == next.id) {
          _startCrossfade(next, plan);
        }
      });
    }
  }

  Future<void> _prepare(Track next, TransitionPlan plan) async {
    if (library.isCloud(next) && prepareSource != null && library.cachedCloudFile(next) == null) {
      // Titre suivant en ligne : préparé en avance pour enchaîner sans blanc.
      try {
        await prepareSource!(next);
      } catch (_) {
        return;
      }
    }
    if (library.playable(next).isEmpty || (!library.isCloud(next) && !library.fileExists(next))) return;
    _preparing = true;
    try {
      await _idle.open(library.playable(next), play: false);
      await _idle.setFilters(_filters);
      await _idle.setVolume(0);
      await _idle.setRate(plan.incomingRate);
      if (plan.incomingStart > Duration.zero) await _idle.seek(plan.incomingStart);
      _preparedId = next.id;
    } finally {
      _preparing = false;
    }
  }

  void _invalidatePrepared() {
    if (isCrossfading) return;
    _preparedId = null;
    _plan = null;
    _planFor = null;
    _startTimer?.cancel();
    _startTimer = null;
  }

  void _startCrossfade(Track next, TransitionPlan plan) {
    _startTimer?.cancel();
    _startTimer = null;
    _recordListen();
    final outgoing = _deck;
    final incoming = _idle;
    final fade = plan.fade;
    queue.next(auto: true);
    _active = 1 - _active;
    _preparedId = null;
    _plan = null;
    _planFor = null;
    lastTransition = plan;
    _current = next;
    _duration = next.duration;
    _listened = Duration.zero;
    _lastPos = plan.incomingStart;
    position.value = plan.incomingStart;
    incoming.setVolume(0);
    incoming.play();
    notifyListeners();

    final start = DateTime.now();
    _fadeTimer = Timer.periodic(tick, (t) {
      final elapsed = DateTime.now().difference(start);
      final x = elapsed.inMicroseconds / fade.inMicroseconds;
      final (gOut, gIn) = Crossfade.safeGains(x);
      final v = _effectiveVolume;
      outgoing.setVolume(gOut * v);
      incoming.setVolume(gIn * v);
      if (x >= 1) {
        t.cancel();
        _fadeTimer = null;
        outgoing.stop();
        outgoing.setRate(1);
        incoming.setVolume(v);
        _rampRate(incoming, plan.incomingRate, plan.rampBack);
        _saveState(force: true);
        notifyListeners();
      }
    });
  }

  /// Retour progressif à la vitesse normale (mode DJ), sans à-coup audible.
  void _rampRate(Deck deck, double from, Duration over) {
    _rampTimer?.cancel();
    if ((from - 1).abs() < 1e-4) return;
    if (over <= Duration.zero) {
      deck.setRate(1);
      return;
    }
    final start = DateTime.now();
    _rampTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      final x = (DateTime.now().difference(start).inMicroseconds / over.inMicroseconds).clamp(0.0, 1.0);
      deck.setRate(from + (1 - from) * x);
      if (x >= 1) {
        t.cancel();
        _rampTimer = null;
      }
    });
  }

  /// Interrompt un fondu en cours (action manuelle) : la piste entrante continue seule.
  void _finishFadeNow() {
    final t = _fadeTimer;
    if (t == null) return;
    t.cancel();
    _fadeTimer = null;
    _idle.stop();
    _idle.setRate(1);
    _deck.setVolume(_effectiveVolume);
    _rampRate(_deck, lastTransition?.incomingRate ?? 1, Duration.zero);
  }

  void _recordListen() {
    final c = _current;
    if (c == null) return;
    final threshold = duration > Duration.zero
        ? Duration(milliseconds: min(30000, duration.inMilliseconds ~/ 2))
        : const Duration(seconds: 30);
    if (_listened >= threshold) library.recordPlay(c, _listened);
    _listened = Duration.zero;
  }

  /// Smart Queue : prolonge l'écoute avec des titres proches (artiste, genre),
  /// en évitant ceux joués récemment. Respecte la désactivation des recommandations.
  bool _extendWithSmartQueue() {
    if (!settings.smartQueue || !settings.recommendations || queue.repeat != QueueRepeat.off) return false;
    final picks = suggestNext(count: 10);
    if (picks.isEmpty) return false;
    queue.addToEnd(picks.map((t) => t.id).toList());
    return true;
  }

  @visibleForTesting
  List<Track> suggestNext({int count = 10}) {
    final recentIds = queue.items.reversed.take(50).toSet();
    final seeds = library.resolve(queue.items.reversed.take(10));
    if (seeds.isEmpty) return const [];
    final artists = seeds.map((t) => t.displayArtist.toLowerCase()).toSet();
    final genres = seeds.map((t) => t.genre.toLowerCase()).where((g) => g.isNotEmpty).toSet();
    // Ambiance du dernier titre : tempo, tonalité et énergie proches = enchaînement naturel.
    final mood = analysisOf?.call(seeds.first.id);
    final scored = <(Track, double)>[];
    final cutoff = DateTime.now().subtract(const Duration(hours: 2));
    for (final t in library.tracks) {
      if (recentIds.contains(t.id)) continue;
      if (t.lastPlayedAt != null && t.lastPlayedAt!.isAfter(cutoff)) continue;
      var s = _random.nextDouble();
      if (artists.contains(t.displayArtist.toLowerCase())) s += 2;
      if (genres.contains(t.genre.toLowerCase())) s += 1.5;
      if (t.favorite) s += 1;
      s += min(t.playCount, 10) / 10;
      final a = mood == null ? null : analysisOf?.call(t.id);
      if (mood != null && a != null) {
        if (tempoRatio(mood.bpm, a.bpm) != null) s += 1;
        if (camelotDistance(mood.key, a.key) <= 1) s += 0.7;
        s += 1 - min(1.0, (mood.energy - a.energy).abs() * 3);
      }
      scored.add((t, s));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return scored.take(count).map((e) => e.$1).toList();
  }

  String _currentFilters() => AudioFilters.build(eq: settings.eqPreset, custom: settings.customEq);

  bool? _normalize;

  void _onSettings() {
    final f = _currentFilters();
    if (f != _filters) {
      _filters = f;
      for (final d in _decks) {
        d.setFilters(f);
      }
      if (!isCrossfading && _current != null) _deck.setVolume(_effectiveVolume);
    }
    if (_normalize != settings.normalize) {
      _normalize = settings.normalize;
      for (final d in _decks) {
        d.setNormalize(settings.normalize);
      }
    }
    _invalidatePrepared();
  }

  void _onLibrary() {
    // Un titre supprimé de la bibliothèque disparaît de la file.
    for (final id in queue.items.toList()) {
      if (library.byId(id) == null) queue.purge(id);
    }
    final c = _current;
    if (c != null) {
      final fresh = library.byId(c.id);
      if (fresh != null && !identical(fresh, c)) {
        _current = fresh;
        notifyListeners();
      }
    }
  }

  // ----------------------------------------------------- Reprise de l'état

  void _saveState({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastSave) < const Duration(seconds: 5)) return;
    _lastSave = now;
    if (queue.isEmpty) {
      settings.playbackState = null;
      return;
    }
    settings.playbackState = jsonEncode({
      'order': queue.items,
      'base': queue.baseOrder,
      'index': queue.index,
      'shuffle': queue.shuffle,
      'repeat': queue.repeat.name,
      'positionMs': position.value.inMilliseconds,
    });
  }

  /// Restaure la file et la position, en pause.
  Future<void> restore() async {
    final raw = settings.playbackState;
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final order = (m['order'] as List).cast<int>().where((id) => library.byId(id) != null).toList();
      if (order.isEmpty) return;
      final base = (m['base'] as List).cast<int>().where((id) => library.byId(id) != null).toList();
      queue.restore(
        order: order,
        base: base,
        index: m['index'] as int,
        shuffle: m['shuffle'] as bool,
        repeat: QueueRepeat.values.byName(m['repeat'] as String),
      );
      await _startCurrent(play: false, at: Duration(milliseconds: m['positionMs'] as int));
    } catch (e) {
      debugPrint('Restauration impossible : $e');
    }
  }

  void clearError() {
    lastError = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _saveState(force: true);
    _fadeTimer?.cancel();
    _startTimer?.cancel();
    _rampTimer?.cancel();
    settings.removeListener(_onSettings);
    library.removeListener(_onLibrary);
    for (final s in _subs) {
      s.cancel();
    }
    for (final d in _decks) {
      d.dispose();
    }
    position.dispose();
    super.dispose();
  }
}
