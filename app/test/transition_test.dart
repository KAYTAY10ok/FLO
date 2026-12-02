import 'package:flo/analysis/audio_analysis.dart';
import 'package:flo/player/crossfade.dart';
import 'package:flo/player/transition.dart';
import 'package:flutter_test/flutter_test.dart';

TrackAnalysis an({double bpm = 120, int key = 0, double energy = .7, int introEnd = 0, int outroStart = 206, double conf = .8, int offsetMs = 100}) =>
    TrackAnalysis(
      bpm: bpm,
      bpmConfidence: conf,
      beatOffset: Duration(milliseconds: offsetMs),
      key: key,
      keyConfidence: 1,
      energy: energy,
      introEnd: Duration(seconds: introEnd),
      outroStart: Duration(seconds: outroStart),
      duration: const Duration(seconds: 210),
    );

TransitionPlan plan(RemixMode m, {TrackAnalysis? out, TrackAnalysis? inc, int fade = 6}) => planTransition(
      mode: m,
      crossfade: Duration(seconds: fade),
      outgoingDuration: const Duration(seconds: 210),
      incomingDuration: const Duration(seconds: 200),
      outgoing: out,
      incoming: inc,
    );

void main() {
  test('Original : coupure franche', () {
    expect(plan(RemixMode.original).style, TransitionStyle.cut);
    expect(plan(RemixMode.original).crossfades, isFalse);
  });

  test('Smooth : fondu réglé', () {
    final p = plan(RemixMode.smooth);
    expect(p.style, TransitionStyle.smooth);
    expect(p.fade, const Duration(seconds: 6));
    expect(p.startAt, const Duration(seconds: 204));
  });

  test('calage du tempo : ±8 %, double ou moitié', () {
    expect(tempoRatio(128, 124), closeTo(128 / 124, 1e-9));
    expect(tempoRatio(128, 64), closeTo(1.0, 1e-9));
    expect(tempoRatio(87, 174), closeTo(1.0, 1e-9));
    expect(tempoRatio(128, 100), isNull);
  });

  test('DJ : 16 temps, sur la grille, tempo calé, premier temps de l\'entrante', () {
    final p = plan(RemixMode.dj, out: an(bpm: 128, offsetMs: 100), inc: an(bpm: 124, offsetMs: 350, key: 7));
    expect(p.style, TransitionStyle.dj);
    expect(p.fade.inMicroseconds / 1e6, closeTo(16 * 60 / 128, 1e-3));
    expect(p.incomingRate, closeTo(128 / 124, 1e-9));
    expect(p.incomingStart, const Duration(milliseconds: 350));
    final beatsFromGrid = (p.startAt.inMicroseconds / 1e6 - 0.1) / (60 / 128);
    expect((beatsFromGrid - beatsFromGrid.round()).abs(), lessThan(1e-3), reason: 'le fondu démarre sur un temps');
    expect(p.startAt + p.fade, lessThanOrEqualTo(const Duration(seconds: 210)));
  });

  test('DJ : tonalités éloignées → 8 temps ; tempos incompatibles → Smooth', () {
    final clash = plan(RemixMode.dj, out: an(bpm: 120, key: 0), inc: an(bpm: 120, key: 6));
    expect(clash.fade.inMicroseconds / 1e6, closeTo(8 * 0.5, 1e-3));
    expect(plan(RemixMode.dj, out: an(bpm: 128), inc: an(bpm: 95)).style, TransitionStyle.smooth);
    expect(plan(RemixMode.dj, out: an(conf: .05), inc: an()).style, TransitionStyle.smooth, reason: 'rythme peu fiable');
    expect(plan(RemixMode.dj).style, TransitionStyle.smooth, reason: 'pas encore analysé');
  });

  test('Cinematic : long fondu couvrant l\'outro (max 25 s)', () {
    expect(plan(RemixMode.cinematic).fade, const Duration(seconds: 12));
    final p = plan(RemixMode.cinematic, out: an(outroStart: 192));
    expect(p.fade, const Duration(seconds: 18));
    expect(plan(RemixMode.cinematic, out: an(outroStart: 150)).fade, const Duration(seconds: 25));
  });

  test('Smart : DJ si énergique et compatible, Cinematic si calme ou longue intro', () {
    expect(plan(RemixMode.smart, out: an(), inc: an(bpm: 122)).style, TransitionStyle.dj);
    expect(plan(RemixMode.smart, out: an(energy: .2), inc: an(energy: .3, bpm: 90)).style, TransitionStyle.cinematic);
    expect(plan(RemixMode.smart, out: an(bpm: 128), inc: an(bpm: 90, introEnd: 12)).style, TransitionStyle.cinematic);
    expect(plan(RemixMode.smart, out: an(bpm: 128), inc: an(bpm: 90)).style, TransitionStyle.smooth);
  });

  test('titre exclu : jamais de fondu', () {
    final p = planTransition(
      mode: RemixMode.dj, crossfade: const Duration(seconds: 6),
      outgoingDuration: const Duration(seconds: 200), incomingDuration: const Duration(seconds: 200),
      outgoing: an(), incoming: an(), excluded: true,
    );
    expect(p.style, TransitionStyle.cut);
  });
}
