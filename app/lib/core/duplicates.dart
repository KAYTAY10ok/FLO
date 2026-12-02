import 'models.dart';

/// Détection des doublons non destructive (cahier p. 8).
///
/// Les variantes artistiques (remix, live, slowed…) ne sont jamais
/// regroupées avec l'original : leur étiquette fait partie de la clé.
enum VariantKind { original, remix, live, acoustic, instrumental, slowed, ultraSlowed, spedUp, bassBoosted, eightD, extract, edit, remaster }

class DuplicateGroup {
  DuplicateGroup(this.key, this.tracks, this.preferred, this.confidence);
  final String key;
  final List<Track> tracks;
  final Track preferred;

  /// 0..1 : élevé = durées et métadonnées très proches.
  final double confidence;
}

class Duplicates {
  const Duplicates._();

  static final _variantPatterns = <VariantKind, RegExp>{
    // Versions communautaires (TikTok…) : toujours gardées à part de l'original.
    // L'ordre compte : « ultra slowed » avant « slowed ».
    VariantKind.ultraSlowed: RegExp(r'\b(ultra|super|extra)[\s-]*slowed\b'),
    VariantKind.slowed: RegExp(r'\b(slowed|reverb)\b'),
    VariantKind.spedUp: RegExp(r'\b(sped[\s-]*up|speed[\s-]*up|nightcore|fast(er)? version)\b'),
    VariantKind.bassBoosted: RegExp(r'\b(bass[\s-]*boost(ed)?|boosted)\b'),
    VariantKind.eightD: RegExp(r'\b8\s*d(\s*audio)?\b'),
    VariantKind.remix: RegExp(r'\b(remix|rmx|bootleg|flip|mashup)\b'),
    VariantKind.live: RegExp(r'\b(live|en direct|concert)\b'),
    VariantKind.acoustic: RegExp(r'\b(acoustic|acoustique|unplugged)\b'),
    VariantKind.instrumental: RegExp(r'\b(instrumental|karaoke)\b'),
    VariantKind.extract: RegExp(r'\b(extrait|snippet|preview|teaser)\b'),
    VariantKind.edit: RegExp(r'\b(radio edit|edit|version courte|short|tiktok version)\b'),
  };

  // Mentions qui ne changent pas l'enregistrement perçu.
  static final _noise = RegExp(
      r'\((?:[^)]*\b(?:remaster(?:ed)?|official|audio|video|clip|lyrics?|paroles|hd|hq|4k|explicit)\b[^)]*)\)|\[(?:[^\]]*\b(?:remaster(?:ed)?|official|audio|video|clip|lyrics?|paroles|hd|hq|4k|explicit)\b[^\]]*)\]|-\s*\d{4}\s*remaster(?:ed)?|\bremaster(?:ed)?\b');
  static final _feat = RegExp(r'[\(\[]?\b(feat\.?|ft\.?|featuring|avec)\b[^\)\]]*[\)\]]?');
  static final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static VariantKind classify(String title) {
    final t = title.toLowerCase();
    for (final e in _variantPatterns.entries) {
      if (e.value.hasMatch(t)) return e.key;
    }
    return VariantKind.original;
  }

  static String normalizeTitle(String title) {
    var t = title.toLowerCase();
    t = t.replaceAll(_noise, ' ');
    t = t.replaceAll(_feat, ' ');
    for (final p in _variantPatterns.values) {
      t = t.replaceAll(p, ' ');
    }
    t = _stripAccents(t);
    return t.replaceAll(_nonWord, ' ').trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String normalizeArtist(String artist) {
    var a = _stripAccents(artist.toLowerCase());
    // Ne garde que l'artiste principal.
    a = a.split(RegExp(r'\s*(?:,|&|\bx\b|\bfeat\.?|\bft\.?|\bfeaturing\b|\bet\b|\band\b)\s*')).first;
    return a.replaceAll(_nonWord, ' ').trim();
  }

  static String keyFor(Track t) => '${normalizeArtist(t.displayArtist)}|${normalizeTitle(t.title)}|${classify(t.title).name}';

  /// Score de qualité pour choisir la version de référence.
  static double qualityScore(Track t) {
    var s = 0.0;
    if (t.isLossless) s += 1000;
    s += (t.bitrate ?? 0) / 1000;
    s += t.durationMs / 60000; // à durée équivalente, la plus longue l'emporte
    if (t.favorite) s += 5;
    return s;
  }

  /// Regroupe les titres probablement identiques (même clé, durées proches).
  static List<DuplicateGroup> find(Iterable<Track> tracks, {Duration tolerance = const Duration(seconds: 4)}) {
    final byKey = <String, List<Track>>{};
    for (final t in tracks) {
      if (t.title.trim().isEmpty) continue;
      byKey.putIfAbsent(keyFor(t), () => []).add(t);
    }
    final groups = <DuplicateGroup>[];
    for (final entry in byKey.entries) {
      if (entry.value.length < 2) continue;
      final sorted = entry.value.toList()..sort((a, b) => a.durationMs.compareTo(b.durationMs));
      // Découpe en grappes de durées proches. Les durées inconnues (0) se joignent à tout.
      var cluster = <Track>[];
      void flush() {
        if (cluster.length >= 2) {
          final best = cluster.reduce((a, b) => qualityScore(a) >= qualityScore(b) ? a : b);
          final known = cluster.where((t) => t.durationMs > 0).map((t) => t.durationMs).toList();
          final spread = known.length < 2 ? tolerance.inMilliseconds : known.last - known.first;
          final conf = (1 - spread / (tolerance.inMilliseconds * 2)).clamp(0.5, 1.0);
          groups.add(DuplicateGroup(entry.key, List.of(cluster), best, conf.toDouble()));
        }
        cluster = [];
      }

      for (final t in sorted) {
        if (cluster.isEmpty || t.durationMs == 0 || cluster.first.durationMs == 0 ||
            (t.durationMs - cluster.first.durationMs).abs() <= tolerance.inMilliseconds) {
          cluster.add(t);
        } else {
          flush();
          cluster.add(t);
        }
      }
      flush();
    }
    groups.sort((a, b) => b.confidence.compareTo(a.confidence));
    return groups;
  }

  static String _stripAccents(String s) {
    const from = 'àáâãäåāèéêëēìíîïīòóôõöøōùúûüūçñÿý';
    const to = 'aaaaaaaeeeeeiiiiiooooooouuuuucnyy';
    final b = StringBuffer();
    for (final r in s.runes) {
      final ch = String.fromCharCode(r);
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString();
  }
}
