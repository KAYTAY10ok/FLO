import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Emplacements de stockage de FLŌ.
///
/// - iOS : la musique copiée va dans `Documents/` (visible dans l'app Fichiers
///   et dans le Finder via le partage de fichiers). Le chemin du conteneur
///   change à chaque mise à jour : on stocke donc `doc:<chemin relatif>`.
/// - Windows : la musique copiée va dans `Musique\FLŌ` ; les fichiers
///   référencés gardent leur chemin absolu.
class FloPaths {
  FloPaths._(this.documents, this.support, this.musicDir);

  final Directory documents;
  final Directory support;

  /// Dossier des copies gérées par FLŌ.
  final Directory musicDir;

  Directory get artworkDir => Directory(p.join(support.path, 'artwork'));
  String get databasePath => p.join(support.path, 'flo.db');

  static const _docPrefix = 'doc:';

  static Future<FloPaths> init() async {
    final support = await getApplicationSupportDirectory();
    Directory docs;
    try {
      docs = await getApplicationDocumentsDirectory();
    } catch (_) {
      // Système sans dossier Documents : on reste dans le dossier de l'app.
      docs = Directory(p.join(support.path, 'Documents'));
    }
    Directory music;
    if (Platform.isIOS) {
      music = Directory(p.join(docs.path, 'Musique'));
    } else {
      music = Directory(p.join(docs.path, 'FLŌ', 'Musique'));
    }
    final paths = FloPaths._(docs, support, music);
    for (final d in [support, music, paths.artworkDir]) {
      if (!d.existsSync()) d.createSync(recursive: true);
    }
    return paths;
  }

  /// Pour les tests.
  factory FloPaths.forTest(Directory root) {
    final paths = FloPaths._(Directory(p.join(root.path, 'docs')), Directory(p.join(root.path, 'support')),
        Directory(p.join(root.path, 'docs', 'Musique')));
    for (final d in [paths.documents, paths.support, paths.musicDir, paths.artworkDir]) {
      d.createSync(recursive: true);
    }
    return paths;
  }

  /// Chemin à enregistrer en base pour un fichier absolu.
  String encode(String absolute) {
    if (p.isWithin(documents.path, absolute)) {
      return _docPrefix + p.relative(absolute, from: documents.path).replaceAll(r'\', '/');
    }
    return absolute;
  }

  /// Chemin absolu utilisable pour un chemin enregistré.
  String resolve(String stored) {
    if (stored.startsWith(_docPrefix)) {
      return p.joinAll([documents.path, ...stored.substring(_docPrefix.length).split('/')]);
    }
    return stored;
  }

  String? artworkFile(String? name) => name == null ? null : p.join(artworkDir.path, name);
}
