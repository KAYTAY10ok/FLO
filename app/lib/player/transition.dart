import 'dart:math' as math;

import '../analysis/audio_analysis.dart';
import 'crossfade.dart';

/// Technique réellement utilisée pour un enchaînement.
enum TransitionStyle { cut, smooth, dj, cinematic }

/// Plan d'un enchaînement entre la piste sortante et la suivante.
class TransitionPlan {
  const TransitionPlan({
    required this.style,
    required this.startAt,
    required this.fade,
    this.incomingStart = Duration.zero,
    this.incomingRate = 1.0,
    this.rampBack = Duration.zero,
  });

  final TransitionStyle style;

  /// Position dans la piste sortante où le fondu commence.
  final Duration startAt;
  final Duration fade;

  /// Position de départ de la piste entrante (premier temps en mode DJ).
  final Duration incomingStart;

  /// Vitesse de lecture de la piste entrante pendant le fondu (calage du tempo).
  final double incomingRate;

  /// Retour progressif à la vitesse normale après le fondu.
  final Duration rampBack;

  bool get crossfades => fade > Duration.zero;

  @override
  String toString() => 'TransitionPlan($style, start=$startAt, fade=$fade, in=$incomingStart, rate=${incomingRate.toStringAsFixed(3)})';
}

/// Écart de tempo maximal corrigé en mode DJ (±8 %, comme un pitch fader).
const maxTempoShift = 0.08;

/// Rapport de vitesse à appliquer à la piste entrante pour caler son tempo sur
/// la sortante (en tenant compte du double ou de la moitié), ou null si trop éloigné.
double? tempoRatio(double outBpm, double inBpm) {
  double? best;
  for (final m in const [0.5, 1.0, 2.0]) {
    final r = outBpm / (inBpm * m);
    if ((r - 1).abs() <= maxTempoShift && (best == null || (r - 1).abs() < (best - 1).abs())) best = r;
  }
  return best;
}

bool _reliable(TrackAnalysis? a) => a != null && a.bpmConfidence >= 0.2;

TransitionPlan planTransition({
  required RemixMode mode,
  required Duration crossfade,
  required Duration outgoingDuration,
  required Duration incomingDuration,
  TrackAnalysis? outgoing,
  TrackAnalysis? incoming,
  bool excluded = false,
}) {
  TransitionPlan cut() => TransitionPlan(style: TransitionStyle.cut, startAt: outgoingDuration, fade: Duration.zero);

  TransitionPlan smooth() {
    final fade = Crossfade.effectiveDuration(crossfade, outgoingDuration, incomingDuration);
    if (fade <= Duration.zero) return cut();
    return TransitionPlan(style: TransitionStyle.smooth, startAt: outgoingDuration - fade, fade: fade);
  }

  TransitionPlan cinematic() {
    final shortest = outgoingDuration < incomingDuration ? outgoingDuration : incomingDuration;
    final cap = Duration(milliseconds: shortest.inMilliseconds ~/ 3);
    var fade = crossfade < const Duration(seconds: 12) ? const Duration(seconds: 12) : crossfade;
    // Le fondu couvre l'outro calme de la piste sortante, jusqu'à 25 s.
    if (outgoing != null) {
      final outro = outgoingDuration - outgoing.outroStart;
      if (outro > fade) fade = outro;
    }
    if (fade > const Duration(seconds: 25)) fade = const Duration(seconds: 25);
    if (fade > cap) fade = cap;
    if (fade <= Duration.zero) return cut();
    return TransitionPlan(style: TransitionStyle.cinematic, startAt: outgoingDuration - fade, fade: fade);
  }

  TransitionPlan? dj() {
    if (!_reliable(outgoing) || !_reliable(incoming)) return null;
    final rate = tempoRatio(outgoing!.bpm, incoming!.bpm);
    if (rate == null) return null;
    // Tonalités compatibles : 16 temps ; sinon 8 temps pour limiter les frottements.
    final beats = camelotDistance(outgoing.key, incoming.key) <= 1 ? 16 : 8;
    final period = 60 / outgoing.bpm;
    var fadeSec = beats * period;
    final shortest = math.min(outgoingDuration.inMilliseconds, incomingDuration.inMilliseconds) / 1000;
    if (fadeSec > shortest / 3) fadeSec = (shortest / 3 / period).floor() * period;
    if (fadeSec < 4) return null;
    final fade = Duration(microseconds: (fadeSec * 1e6).round());
    // Le fondu démarre sur un temps de la piste sortante ; l'entrante démarre sur son premier temps.
    final startAt = outgoing.beatBefore(outgoingDuration - fade);
    return TransitionPlan(
      style: TransitionStyle.dj,
      startAt: startAt,
      fade: fade,
      incomingStart: incoming.beatOffset,
      incomingRate: rate,
      rampBack: Duration(microseconds: (8 * 60e6 / incoming.bpm).round()),
    );
  }

  if (excluded) return cut();
  switch (mode) {
    case RemixMode.original:
      return cut();
    case RemixMode.smooth:
      return smooth();
    case RemixMode.cinematic:
      return cinematic();
    case RemixMode.dj:
      return dj() ?? smooth();
    case RemixMode.smart:
      final d = dj();
      final calm = (outgoing?.energy ?? 1) < 0.4 && (incoming?.energy ?? 1) < 0.4;
      final longOutro = outgoing != null && outgoingDuration - outgoing.outroStart >= const Duration(seconds: 8);
      final longIntro = incoming != null && incoming.introEnd >= const Duration(seconds: 8);
      if (d != null && (outgoing!.energy >= 0.45 || incoming!.energy >= 0.45)) return d;
      if (calm || longOutro || longIntro) return cinematic();
      return d ?? smooth();
  }
}
