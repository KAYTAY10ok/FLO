import 'dart:math' as math;

/// Modes AutoRemix (cahier p. 6). DJ, Cinematic et Smart s'appuient sur
/// l'analyse audio (tempo, grille, tonalité, énergie, intro/outro) ; sans
/// analyse fiable, ils se replient sur Smooth.
enum RemixMode { original, smooth, dj, cinematic, smart }

/// Courbes de gain à puissance constante : la somme des puissances reste 1,
/// ce qui évite le creux de volume d'un fondu linéaire.
class Crossfade {
  const Crossfade._();

  /// Gain de la piste sortante pour une progression [t] ∈ [0, 1].
  static double outGain(double t) => math.cos(_c(t) * math.pi / 2);

  /// Gain de la piste entrante pour une progression [t] ∈ [0, 1].
  static double inGain(double t) => math.sin(_c(t) * math.pi / 2);

  /// Gains (sortant, entrant) avec marge anti-saturation : la somme des
  /// amplitudes ne dépasse jamais [headroom] (deux sources corrélées au
  /// milieu du fondu atteindraient sinon 1,41).
  static (double, double) safeGains(double t, {double headroom = 1.1}) {
    final o = outGain(t), i = inGain(t);
    final sum = o + i;
    final k = sum > headroom ? headroom / sum : 1.0;
    return (o * k, i * k);
  }

  static double _c(double t) => t.isNaN ? 0 : t.clamp(0.0, 1.0);

  /// Durée effective du fondu : jamais plus d'un tiers de la plus courte piste,
  /// pour ne pas chevaucher des morceaux très brefs.
  static Duration effectiveDuration(Duration requested, Duration outgoing, Duration incoming) {
    if (requested <= Duration.zero) return Duration.zero;
    var limit = requested;
    for (final d in [outgoing, incoming]) {
      if (d > Duration.zero) {
        final third = Duration(milliseconds: d.inMilliseconds ~/ 3);
        if (third < limit) limit = third;
      }
    }
    return limit;
  }

  /// Volume de fondu pour la minuterie de sommeil (diminution linéaire en dB).
  static double sleepFade(Duration remaining, Duration fadeLength) {
    if (fadeLength <= Duration.zero || remaining >= fadeLength) return 1;
    if (remaining <= Duration.zero) return 0;
    final t = remaining.inMilliseconds / fadeLength.inMilliseconds;
    // De 0 dB à -40 dB : perçu comme une baisse régulière.
    final db = -40 * (1 - t);
    return math.pow(10, db / 20).toDouble();
  }
}
