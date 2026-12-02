import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Langue active, fournie au-dessus de toute l'app (utilisable partout,
/// y compris dans les constructeurs de listes).
class FloLanguage extends InheritedWidget {
  const FloLanguage({super.key, required this.english, required super.child});
  final bool english;

  static String resolve(String setting) =>
      setting == 'system' ? (ui.PlatformDispatcher.instance.locale.languageCode == 'en' ? 'en' : 'fr') : setting;

  @override
  bool updateShouldNotify(FloLanguage oldWidget) => english != oldWidget.english;
}

/// Traductions FR/EN légères : `context.tr('Bibliothèque', 'Library')`.
/// Le français est la langue de référence.
extension Tr on BuildContext {
  bool get isEnglish => dependOnInheritedWidgetOfExactType<FloLanguage>()?.english ?? false;

  String tr(String fr, String en) => isEnglish ? en : fr;
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

String formatLongDuration(BuildContext context, Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h == 0) return '$m min';
  return context.tr('$h h $m min', '$h h $m min');
}

String formatBytes(int bytes) {
  const units = ['o', 'Ko', 'Mo', 'Go', 'To'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
}
