import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/library.dart';
import '../core/models.dart';
import '../core/settings.dart';
import 'audio_analysis.dart';
import 'pcm_extractor.dart';

typedef PcmDecoder = Future<Int16List?> Function(String path, String tempWav);

/// Analyse la bibliothèque en arrière-plan, un titre à la fois, en priorité
/// les titres de la file d'attente. Les résultats sont enregistrés en base.
class AnalysisService extends ChangeNotifier {
  AnalysisService(this.library, this.settings, {PcmDecoder? decoder, this.pause = const Duration(milliseconds: 400)})
      : _decode = decoder ?? decodeToPcm {
    for (final e in library.db.analyses().entries) {
      final data = e.value;
      if (data == null) {
        _failed.add(e.key);
      } else {
        try {
          _cache[e.key] = TrackAnalysis.fromMap((jsonDecode(data) as Map).cast<String, Object?>());
        } catch (_) {}
      }
    }
    settings.addListener(_onSettings);
    library.addListener(_kick);
  }

  final Library library;
  final Settings settings;
  final PcmDecoder _decode;
  final Duration pause;
  final _cache = <int, TrackAnalysis>{};
  final _failed = <int>{};
  final _priority = <int>[];
  bool _running = false;
  bool _disposed = false;
  int? current;

  /// Titres prioritaires (file d'attente), fournis par le lecteur.
  List<int> Function()? upcoming;

  TrackAnalysis? of(int trackId) => _cache[trackId];
  bool failed(int trackId) => _failed.contains(trackId);

  int get analyzedCount => library.tracks.where((t) => _cache.containsKey(t.id) || _failed.contains(t.id)).length;
  int get totalCount => library.tracks.length;
  bool get running => _running;

  void _onSettings() {
    if (settings.autoAnalyze) _kick();
  }

  /// Analyse ce titre dès que possible.
  void prioritize(Iterable<int> ids) {
    for (final id in ids.toList().reversed) {
      if (_cache.containsKey(id) || _failed.contains(id)) continue;
      _priority.remove(id);
      _priority.insert(0, id);
    }
    _kick(force: true);
  }

  /// Oublie toutes les analyses (elles seront refaites).
  void reset() {
    library.db.clearAnalyses();
    _cache.clear();
    _failed.clear();
    notifyListeners();
    _kick();
  }

  void start() => _kick();

  Track? _next(bool onlyPriority) {
    bool todo(int id) => !_cache.containsKey(id) && !_failed.contains(id) && library.byId(id) != null;
    while (_priority.isNotEmpty) {
      final id = _priority.removeAt(0);
      if (todo(id)) return library.byId(id);
    }
    for (final id in upcoming?.call() ?? const <int>[]) {
      if (todo(id)) return library.byId(id);
    }
    if (onlyPriority) return null;
    for (final t in library.tracks) {
      if (todo(t.id) && library.fileExists(t)) return t;
    }
    return null;
  }

  void _kick({bool force = false}) {
    if (_running || _disposed) return;
    if (!settings.autoAnalyze && !force && _priority.isEmpty) return;
    _running = true;
    unawaited(_loop());
  }

  Future<void> _loop() async {
    try {
      while (!_disposed) {
        // Pas d'analyse pendant un import : le disque et le processeur sont occupés.
        final importing = library.importProgress != null && !library.importProgress!.finished;
        if (importing) {
          await Future<void>.delayed(const Duration(seconds: 2));
          continue;
        }
        final t = _next(!settings.autoAnalyze);
        if (t == null) break;
        current = t.id;
        notifyListeners();
        await _analyze(t);
        current = null;
        notifyListeners();
        await Future<void>.delayed(pause);
      }
    } finally {
      _running = false;
      current = null;
    }
  }

  Future<void> _analyze(Track t) async {
    final source = library.playable(t);
    if (source.isEmpty) return;
    final temp = p.join(library.paths.support.path, 'analysis-${t.id}.wav');
    TrackAnalysis? result;
    try {
      final pcm = await _decode(source, temp);
      if (pcm != null) result = await Isolate.run(() => analyzePcm(pcm, analysisSampleRate));
    } catch (e) {
      debugPrint('Analyse impossible pour ${t.title} : $e');
    }
    if (_disposed) return;
    if (result == null) {
      _failed.add(t.id);
      library.db.saveAnalysis(t.id, null);
    } else {
      _cache[t.id] = result;
      library.db.saveAnalysis(t.id, jsonEncode(result.toMap()));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    settings.removeListener(_onSettings);
    library.removeListener(_kick);
    super.dispose();
  }
}
