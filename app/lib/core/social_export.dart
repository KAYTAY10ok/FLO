import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'smart_import.dart';

/// Lit un export (ZIP, JSON ou TXT) et retourne toutes les entrées trouvées.
List<FindEntry> readSocialExport(String path) {
  if (path.toLowerCase().endsWith('.zip')) {
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final all = <FindEntry>[];
    for (final f in archive.files) {
      final name = f.name.toLowerCase();
      if (!f.isFile || !(name.endsWith('.json') || name.endsWith('.txt'))) continue;
      // Les exports contiennent aussi des messages, commentaires… : on vise
      // les fichiers de favoris, mentions J'aime et enregistrements.
      final relevant = RegExp(r'user_data|like|favorite|favourite|saved|sound|activity').hasMatch(name);
      if (!relevant) continue;
      all.addAll(parseDataExport(utf8.decode(f.content, allowMalformed: true)));
    }
    final seen = <String>{};
    return all.where((e) => seen.add(e.url)).toList()
      ..sort((a, b) => (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0)));
  }
  return parseDataExport(File(path).readAsStringSync());
}

