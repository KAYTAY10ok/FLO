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

  static String build({required EqPreset eq, required bool normalize, required bool limiter, List<double>? custom}) {
    final f = <String>[];
    final gains = eq == EqPreset.custom ? (custom ?? const [0, 0, 0, 0, 0]) : presets[eq]!;
    for (var i = 0; i < bands.length; i++) {
      if (gains[i] == 0) continue;
      f.add('lavfi=[equalizer=f=${bands[i]}:t=o:w=1.5:g=${gains[i].toStringAsFixed(1)}]');
    }
    if (normalize) f.add('lavfi=[dynaudnorm=f=250:g=15:p=0.9]');
    // Le limiteur protège surtout quand l'égaliseur ajoute du gain.
    if (limiter) f.add('lavfi=[alimiter=limit=0.95:level=disabled]');
    return f.join(',');
  }
}
