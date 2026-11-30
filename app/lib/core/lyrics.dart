/// Paroles : analyse du format LRC (horodaté) ou texte brut.
class LyricLine {
  const LyricLine(this.time, this.text);
  final Duration? time;
  final String text;
}

class Lyrics {
  const Lyrics(this.lines, {required this.synced});
  final List<LyricLine> lines;
  final bool synced;

  static final _tag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final _meta = RegExp(r'^\[(ar|ti|al|by|offset|length|re|ve|au|#):.*\]$', caseSensitive: false);
  static final _offset = RegExp(r'^\[offset:\s*([+-]?\d+)\]', caseSensitive: false);

  static Lyrics? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final rawLines = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    var offsetMs = 0;
    final timed = <LyricLine>[];
    final plain = <LyricLine>[];
    for (final line in rawLines) {
      final trimmed = line.trim();
      final off = _offset.firstMatch(trimmed);
      if (off != null) {
        offsetMs = int.tryParse(off.group(1)!) ?? 0;
        continue;
      }
      if (_meta.hasMatch(trimmed)) continue;
      final matches = _tag.allMatches(trimmed).toList();
      if (matches.isEmpty) {
        plain.add(LyricLine(null, trimmed));
        continue;
      }
      final text = trimmed.substring(matches.last.end).trim();
      for (final m in matches) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        final fracStr = m.group(3);
        var ms = 0;
        if (fracStr != null) {
          ms = int.parse(fracStr.padRight(3, '0').substring(0, 3));
        }
        timed.add(LyricLine(Duration(minutes: min, seconds: sec, milliseconds: ms), text));
      }
    }
    if (timed.isNotEmpty) {
      // Un décalage positif fait apparaître les paroles plus tôt (convention LRC).
      final adjusted = timed
          .map((l) => LyricLine(l.time! - Duration(milliseconds: offsetMs), l.text))
          .map((l) => l.time! < Duration.zero ? LyricLine(Duration.zero, l.text) : l)
          .toList()
        ..sort((a, b) => a.time!.compareTo(b.time!));
      return Lyrics(adjusted, synced: true);
    }
    while (plain.isNotEmpty && plain.first.text.isEmpty) {
      plain.removeAt(0);
    }
    while (plain.isNotEmpty && plain.last.text.isEmpty) {
      plain.removeLast();
    }
    return plain.isEmpty ? null : Lyrics(plain, synced: false);
  }

  /// Index de la ligne active à [position], ou -1 avant la première ligne.
  int indexAt(Duration position) {
    if (!synced) return -1;
    var lo = 0, hi = lines.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].time! <= position) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }
}
