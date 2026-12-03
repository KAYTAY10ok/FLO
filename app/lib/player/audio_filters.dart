import 'dart:math' as math;

import '../core/settings.dart';

/// Construit la chaîne de filtres audio mpv (libavfilter) :
/// égaliseur, normalisation du volume et limiteur anti-saturation.
class AudioFilters {
  const AudioFilters._();

  static const bands = [60, 230, 910, 3600, 14000];

  /// Gains en dB par bande pour chaque préréglage.
  static const presets = <EqPreset, List<double>>{
    EqPreset.flat: [0, 0, 0, 0, 0],
    EqPreset.bass: [6, 3, 0, 0, 0],
    EqPreset.vocal: [-2, 0, 3, 3, 0],
    EqPreset.treble: [0, 0, 0, 3, 6],
    EqPreset.rock: [4, 2, -1, 2, 4],
    EqPreset.electronic: [5, 2, 0, 2, 4],
    EqPreset.acoustic: [2, 1, 1, 2, 2],
    EqPreset.night: [-3, -1, 1, 1, -3],
  };

  static const bandLabels = ['60 Hz', '230 Hz', '910 Hz', '3,6 kHz', '14 kHz'];

  /// Chaîne d'effets mpv : seulement l'égaliseur (filtre `equalizer`), le
  /// seul présent dans les bibliothèques audio embarquées sur Windows et iPhone.
  /// La normalisation passe par ReplayGain (mpv), la protection contre la
  /// saturation par le volume ([headroom]) : aucun filtre manquant ne peut
  /// bloquer la lecture.
  static String build({required EqPreset eq, List<double>? custom}) {
    final f = <String>[];
    for (final (i, g) in gains(eq, custom).indexed) {
      if (g == 0) continue;
      f.add('lavfi=[equalizer=f=${bands[i]}:t=o:w=1.5:g=${g.toStringAsFixed(1)}]');
    }
    return f.join(',');
  }

  static List<double> gains(EqPreset eq, List<double>? custom) =>
      eq == EqPreset.custom ? (custom ?? const [0, 0, 0, 0, 0]) : presets[eq]!;

  /// Protection anti-saturation : quand l'égaliseur ajoute du gain, le volume
  /// baisse d'autant (gain maximal en dB → facteur linéaire ≤ 1).
  static double headroom({required EqPreset eq, List<double>? custom, required bool limiter}) {
    if (!limiter) return 1;
    final maxGain = gains(eq, custom).fold<double>(0, (m, g) => g > m ? g : m);
    return maxGain <= 0 ? 1 : math.pow(10, -maxGain / 20).toDouble();
  }
}
