import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flo/analysis/audio_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

const sr = 11025;

/// Battement synthétique : coup de grosse caisse (sinus amorti) + accord tenu.
Int16List synth({
  required double bpm,
  double offset = 0,
  int seconds = 30,
  List<double> chord = const [220, 261.63, 329.63], // la mineur
  double quietIntro = 0,
  double quietOutro = 0,
}) {
  final n = seconds * sr;
  final out = Int16List(n);
  final period = 60 / bpm;
  for (var i = 0; i < n; i++) {
    final t = i / sr;
    var v = 0.0;
    for (final f in chord) {
      v += 0.08 * math.sin(2 * math.pi * f * t);
    }
    if (t >= offset) {
      final since = (t - offset) % period;
      v += 0.6 * math.exp(-since * 30) * math.sin(2 * math.pi * 60 * since);
    }
    if (t < quietIntro || t > seconds - quietOutro) v *= 0.08;
    out[i] = (v.clamp(-1.0, 1.0) * 32767).round();
  }
  return out;
}

void main() {
  test('tempo et grille : 128 BPM, premier temps à 250 ms', () {
    final a = analyzePcm(synth(bpm: 128, offset: 0.25), sr)!;
    expect(a.bpm, closeTo(128, 1.5));
    final period = 60 / 128;
    final err = ((a.beatOffset.inMicroseconds / 1e6 - 0.25) / period);
    final phaseErr = (err - err.round()).abs() * period;
    expect(phaseErr, lessThan(0.03), reason: 'grille calée à 30 ms près');
    expect(a.bpmConfidence, greaterThan(0.2));
  });

  test('tempos variés, ramenés entre 70 et 180', () {
    for (final bpm in [84.0, 100.0, 140.0, 174.0]) {
      final a = analyzePcm(synth(bpm: bpm), sr)!;
      expect(a.bpm, closeTo(bpm, bpm * 0.02), reason: '$bpm BPM');
    }
  });

  test('tonalité : la mineur (8A) et do majeur (8B)', () {
    final am = analyzePcm(synth(bpm: 120, chord: const [220, 261.63, 329.63, 110]), sr)!;
    expect(am.camelot, '8A');
    final c = analyzePcm(synth(bpm: 120, chord: const [261.63, 329.63, 392.0, 130.81]), sr)!;
    expect(c.camelot, '8B');
    expect(c.keyName, 'Do majeur');
  });

  test('énergie, intro et outro calmes', () {
    final a = analyzePcm(synth(bpm: 120, seconds: 40, quietIntro: 8, quietOutro: 6), sr)!;
    expect(a.introEnd.inSeconds, inInclusiveRange(7, 9));
    expect(a.outroStart.inSeconds, inInclusiveRange(33, 35));
    expect(a.energy, greaterThan(0.3));
  });

  test('roue de Camelot', () {
    expect(camelotOf(0), '8B'); // do majeur
    expect(camelotOf(7), '9B'); // sol majeur
    expect(camelotOf(21), '8A'); // la mineur
    expect(camelotOf(16), '9A'); // mi mineur
    expect(camelotDistance(0, 21), 1, reason: 'relatif majeur/mineur');
    expect(camelotDistance(0, 7), 1, reason: 'quinte');
    expect(camelotDistance(0, 6), 6);
  });

  test('grille : temps suivant et précédent', () {
    const a = TrackAnalysis(
      bpm: 120, bpmConfidence: 1, beatOffset: Duration(milliseconds: 100), key: 0, keyConfidence: 1,
      energy: .5, introEnd: Duration.zero, outroStart: Duration(seconds: 60), duration: Duration(seconds: 60),
    );
    expect(a.nextBeat(const Duration(milliseconds: 1000)), const Duration(milliseconds: 1100));
    expect(a.beatBefore(const Duration(milliseconds: 1000)), const Duration(milliseconds: 600));
    expect(TrackAnalysis.fromMap(a.toMap()).toMap(), a.toMap());
  });

  test('signal trop court : pas d\'analyse', () {
    expect(analyzePcm(Int16List(sr * 3), sr), isNull);
  });
}
