import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flo/core/import_kind.dart';
import 'package:flo/core/importer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('flo_kind'));
  tearDown(() => dir.deleteSync(recursive: true));

  String write(String name, List<int> bytes) {
    final f = File(p.join(dir.path, name))..writeAsBytesSync(bytes);
    return f.path;
  }

  String zip(String name, Map<String, List<int>> entries) {
    final archive = Archive();
    for (final e in entries.entries) {
      archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    return write(name, ZipEncoder().encode(archive));
  }

  final export = utf8.encode(jsonEncode({
    'Likes and Favorites': {
      'Favorite Sounds': {
        'FavoriteSoundList': [
          for (var i = 1; i <= 3; i++) {'Date': '2026-11-02 10:00:00', 'Link': 'https://m.tiktok.com/h5/share/music/700000000$i.html'},
        ],
      },
    },
  }));

  test('export TikTok en JSON ou dans un ZIP (tel que TikTok le fournit)', () {
    expect(classifyImport(write('user_data_tiktok.json', export)), ImportKind.socialExport);
    expect(classifyImport(zip('TikTok_Data_123.zip', {'user_data_tiktok.json': export})), ImportKind.socialExport);
  });

  test('sauvegarde FLŌ, même renommée en .zip', () {
    final entries = {
      'manifest.json': utf8.encode(jsonEncode({'app': 'FLŌ', 'version': '1.9.0', 'files': 0})),
      'flo.db': [0, 1, 2],
      'settings.json': utf8.encode('{}'),
    };
    expect(classifyImport(zip('FLO-sauvegarde.flo', entries)), ImportKind.backup);
    expect(classifyImport(zip('copie.zip', entries)), ImportKind.backup);
  });

  test('ZIP de musique : titres extraits sans sortir du dossier', () {
    final path = zip('sons.zip', {
      'Album/un.mp3': [1, 2, 3],
      'deux.m4a': [4, 5],
      '../../evasion.mp3': [6],
      '__MACOSX/Album/._un.mp3': [7],
      '.cache.mp3': [8],
      'notes.txt': utf8.encode('rien'),
    });
    expect(classifyImport(path), ImportKind.musicZip);
    expect(zipMediaCount(path), 3);

    final out = p.join(dir.path, 'extrait');
    final files = extractMediaFromZip(path, out);
    expect(files.map(p.basename), ['un.mp3', 'deux.m4a', 'evasion.mp3']);
    for (final f in files) {
      expect(p.isWithin(out, f), isTrue);
    }
    expect(File(files.first).readAsBytesSync(), [1, 2, 3]);

    // Deuxième extraction au même endroit : rien n'est écrasé.
    final again = extractMediaFromZip(path, out);
    expect(again.map(p.basename), ['un (2).mp3', 'deux (2).m4a', 'evasion (2).mp3']);
  });

  test('audio direct, et fichiers sans rapport', () {
    expect(classifyImport(write('son.mp3', [1])), ImportKind.media);
    expect(classifyImport(zip('photos.zip', {'a.jpg': [1, 2]})), ImportKind.unknown);
    expect(classifyImport(write('liste.txt', utf8.encode('courses : pain, lait'))), ImportKind.unknown);
    expect(classifyImport(write('abime.zip', [1, 2, 3, 4])), ImportKind.unknown);
  });
}
