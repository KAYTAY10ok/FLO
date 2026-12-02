import 'dart:math' as math;
import 'dart:typed_data';

/// Extraction de couleur dominante pour le thème adaptatif.
/// Fonction pure sur des pixels RGBA, testable sans moteur graphique.
class PaletteResult {
  const PaletteResult(this.dominant, this.vibrant, this.isDark);

  /// Couleurs au format 0xAARRGGBB.
  final int dominant;
  final int vibrant;
  final bool isDark;
}

class Palette {
  const Palette._();

  static PaletteResult fromRgba(Uint8List rgba) {
    // Histogramme sur 4 bits par canal.
    final counts = <int, int>{};
    final sums = <int, List<int>>{};
    var lumSum = 0.0;
    var n = 0;
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final a = rgba[i + 3];
      if (a < 128) continue;
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
      counts[key] = (counts[key] ?? 0) + 1;
      final s = sums.putIfAbsent(key, () => [0, 0, 0]);
      s[0] += r;
      s[1] += g;
      s[2] += b;
      lumSum += _luminance(r, g, b);
      n++;
    }
    if (n == 0) return const PaletteResult(0xFF1A1F3A, 0xFF5B7CFA, true);

    int avgColor(int key) {
      final s = sums[key]!;
      final c = counts[key]!;
      return 0xFF000000 | ((s[0] ~/ c) << 16) | ((s[1] ~/ c) << 8) | (s[2] ~/ c);
    }

    var domKey = counts.keys.first;
    var vibKey = domKey;
    var bestVib = -1.0;
    for (final e in counts.entries) {
      if (e.value > counts[domKey]!) domKey = e.key;
      final c = avgColor(e.key);
      final hsl = _hsl(c);
      // Favorise les couleurs saturées de luminosité moyenne, pondérées par fréquence.
      final score = hsl.$2 * (1 - (hsl.$3 - 0.5).abs() * 1.6) * math.sqrt(e.value);
      if (score > bestVib) {
        bestVib = score;
        vibKey = e.key;
      }
    }
    final dominant = avgColor(domKey);
    var vibrant = avgColor(vibKey);
    if (_hsl(vibrant).$2 < 0.15) vibrant = 0xFF5B7CFA; // pochette grise → accent FLŌ
    return PaletteResult(dominant, vibrant, lumSum / n < 0.5);
  }

  static double _luminance(int r, int g, int b) => (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;

  /// (teinte 0..360, saturation 0..1, luminosité 0..1)
  static (double, double, double) _hsl(int argb) {
    final r = ((argb >> 16) & 0xFF) / 255, g = ((argb >> 8) & 0xFF) / 255, b = (argb & 0xFF) / 255;
    final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
    final l = (mx + mn) / 2;
    if (mx == mn) return (0, 0, l);
    final d = mx - mn;
    final s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn);
    double h;
    if (mx == r) {
      h = (g - b) / d + (g < b ? 6 : 0);
    } else if (mx == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    return (h * 60, s, l);
  }
}
