import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'database.dart';
import 'paths.dart';

/// Contenu d'une sauvegarde, avant de la créer ou de la restaurer.
class BackupInfo {
  const BackupInfo({required this.files, required this.bytes, this.version, this.created});

  /// Fichiers de musique et d'images inclus.
  final int files;
  final int bytes;
  final String? version;
  final DateTime? created;
}

/// Sauvegarde complète de FLŌ dans un seul fichier `.flo` (un zip) :
/// bibliothèque (playlists, favoris, sons TikTok, comptes connectés),
/// réglages, pochettes, musique et sons hors ligne.
///
/// Sert à passer d'une installation à une autre sans rien perdre : sur
/// iPhone, une app installée avec Sideloadly puis avec SideStore n'a pas le
/// même identifiant, donc pas le même dossier de données. La restauration
/// se fait au démarrage suivant, avant l'ouverture de la base.
class Backup {
  Backup(this.paths);

  final FloPaths paths;

  static const extension = 'flo';
  static const _manifest = 'manifest.json';
  static const _database = 'flo.db';
  static const _settings = 'settings.json';
  static const _artwork = 'artwork/';
  static const _documents = 'documents/';

  /// Une sauvegarde vient d'être restaurée à ce démarrage (message à afficher).
  static bool justRestored = false;

  /// Sauvegarde en attente de restauration (appliquée au prochain démarrage).
  File get pendingFile => File(p.join(paths.support.path, 'restore.$extension'));

  /// Musique gardée par FLŌ : tout le dossier Documents sur iPhone (propre à
  /// l'app), seulement le dossier Musique de FLŌ ailleurs (Windows : le
  /// dossier Documents est celui de l'utilisateur).
  Directory get _musicRoot => Platform.isIOS ? paths.documents : paths.musicDir;

  Iterable<File> _filesIn(Directory dir) sync* {
    if (!dir.existsSync()) return;
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      // Ni les sauvegardes elles-mêmes, ni les fichiers temporaires.
      if (p.extension(e.path).toLowerCase() == '.$extension' || p.basename(e.path).startsWith('.')) continue;
      yield e;
    }
  }

  /// Taille de la sauvegarde à créer.
  BackupInfo measure({bool music = true}) {
    final files = [..._filesIn(paths.artworkDir), if (music) ..._filesIn(_musicRoot)];
    var bytes = File(paths.databasePath).existsSync() ? File(paths.databasePath).lengthSync() : 0;
    for (final f in files) {
      bytes += f.lengthSync();
    }
    return BackupInfo(files: files.length, bytes: bytes);
  }

  /// Crée la sauvegarde dans [destDir] ; renvoie le fichier créé.
  Future<File> create({
    required FloDatabase db,
    required String destDir,
    required String version,
    bool music = true,
    void Function(int done, int total)? progress,
  }) async {
    Directory(destDir).createSync(recursive: true);
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final out = File(p.join(destDir, 'FLO-sauvegarde-$day.$extension'));
    final tmp = Directory.systemTemp.createTempSync('flo_backup');
    try {
      // Copie cohérente de la base, même pendant l'écoute.
      final dbCopy = p.join(tmp.path, _database);
      db.snapshotTo(dbCopy);
      final prefs = await SharedPreferences.getInstance();
      final values = <String, Object?>{for (final k in prefs.getKeys()) k: prefs.get(k)};

      final artwork = _filesIn(paths.artworkDir).toList();
      final media = music ? _filesIn(_musicRoot).toList() : <File>[];
      final total = artwork.length + media.length;
      var done = 0;

      final zip = ZipFileEncoder()..create(out.path);
      zip.addArchiveFile(ArchiveFile.string(
          _manifest,
          jsonEncode({
            'app': 'FLŌ',
            'version': version,
            'created': DateTime.now().toIso8601String(),
            'platform': Platform.operatingSystem,
            'files': total,
          })));
      zip.addArchiveFile(ArchiveFile.string(_settings, jsonEncode(values)));
      await zip.addFile(File(dbCopy), _database);
      // Images et audio sont déjà compressés : stockés tels quels (plus rapide).
      for (final f in artwork) {
        await zip.addFile(f, _artwork + _relative(f.path, paths.artworkDir.path), 0);
        progress?.call(++done, total);
      }
      for (final f in media) {
        await zip.addFile(f, _documents + _relative(f.path, paths.documents.path), 0);
        progress?.call(++done, total);
      }
      await zip.close();
      return out;
    } finally {
      tmp.deleteSync(recursive: true);
    }
  }

  static String _relative(String path, String from) => p.relative(path, from: from).replaceAll(r'\', '/');

  /// Lit l'en-tête d'une sauvegarde (null si ce n'en est pas une).
  static BackupInfo? inspect(String file) {
    InputFileStream? input;
    try {
      input = InputFileStream(file);
      final archive = ZipDecoder().decodeStream(input);
      final manifest = archive.findFile(_manifest);
      if (manifest == null || archive.findFile(_database) == null) return null;
      final info = jsonDecode(utf8.decode(manifest.readBytes()!)) as Map<String, Object?>;
      if (info['app'] != 'FLŌ') return null;
      var bytes = 0;
      var files = 0;
      for (final f in archive.files) {
        if (!f.isFile) continue;
        bytes += f.size;
        if (f.name.startsWith(_artwork) || f.name.startsWith(_documents)) files++;
      }
      return BackupInfo(
        files: files,
        bytes: bytes,
        version: info['version'] as String?,
        created: DateTime.tryParse(info['created'] as String? ?? ''),
      );
    } catch (_) {
      return null;
    } finally {
      input?.closeSync();
    }
  }

  /// Prépare la restauration : la sauvegarde est copiée et appliquée au
  /// prochain démarrage de FLŌ (avant l'ouverture de la bibliothèque).
  Future<void> stage(String file) async {
    if (inspect(file) == null) throw const FormatException('Ce fichier n\'est pas une sauvegarde FLŌ');
    paths.support.createSync(recursive: true);
    await File(file).copy(pendingFile.path);
  }

  /// Au démarrage : restaure la sauvegarde en attente. Remplace la
  /// bibliothèque et les réglages ; ajoute pochettes et musique. Renvoie
  /// true si une sauvegarde a été restaurée.
  Future<bool> applyPending() async {
    final file = pendingFile;
    if (!file.existsSync()) return false;
    final input = InputFileStream(file.path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      if (archive.findFile(_manifest) == null || archive.findFile(_database) == null) return false;
      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        final name = entry.name;
        String? dest;
        if (name == _database) {
          // Nouvelle base à la place de l'ancienne (et de ses journaux).
          for (final suffix in ['', '-wal', '-shm', '-journal']) {
            final old = File(paths.databasePath + suffix);
            if (old.existsSync()) old.deleteSync();
          }
          dest = paths.databasePath;
        } else if (name.startsWith(_artwork)) {
          dest = _inside(paths.artworkDir.path, name.substring(_artwork.length));
        } else if (name.startsWith(_documents)) {
          dest = _inside(paths.documents.path, name.substring(_documents.length));
        } else if (name == _settings) {
          await _restoreSettings(jsonDecode(utf8.decode(entry.readBytes()!)) as Map<String, Object?>);
          continue;
        }
        if (dest == null) continue;
        Directory(p.dirname(dest)).createSync(recursive: true);
        final out = OutputFileStream(dest);
        entry.writeContent(out);
        await out.close();
      }
      justRestored = true;
      return true;
    } finally {
      await input.close();
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// Chemin [relative] dans [root], ou null s'il en sortirait (« .. »).
  static String? _inside(String root, String relative) {
    if (relative.isEmpty) return null;
    final dest = p.normalize(p.joinAll([root, ...relative.split('/')]));
    return p.isWithin(root, dest) ? dest : null;
  }

  static Future<void> _restoreSettings(Map<String, Object?> values) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    for (final MapEntry(:key, :value) in values.entries) {
      switch (value) {
        case final bool v:
          await prefs.setBool(key, v);
        case final int v:
          await prefs.setInt(key, v);
        case final double v:
          await prefs.setDouble(key, v);
        case final String v:
          await prefs.setString(key, v);
        case final List<Object?> v:
          await prefs.setStringList(key, [for (final x in v) '$x']);
      }
    }
  }
}
