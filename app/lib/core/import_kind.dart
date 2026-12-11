import 'package:path/path.dart' as p;

import 'backup.dart';
import 'importer.dart';
import 'smart_import.dart';
import 'social_export.dart';

/// Ce qu'est un fichier choisi ou reçu, pour l'envoyer au bon endroit.
enum ImportKind {
  /// Audio ou vidéo : dans la bibliothèque.
  media,

  /// Sauvegarde FLŌ (.flo) : restauration.
  backup,

  /// Export de données TikTok ou Instagram (ZIP, JSON, TXT) : sons favoris, liens.
  socialExport,

  /// ZIP contenant de la musique : titres extraits.
  musicZip,

  unknown,
}

/// Reconnaît un fichier d'après son contenu (l'extension seule ne suffit pas :
/// un export TikTok et une sauvegarde FLŌ sont tous deux des ZIP).
ImportKind classifyImport(String path) {
  if (isSupportedMedia(path)) return ImportKind.media;
  final ext = p.extension(path).toLowerCase();
  if (ext == '.${Backup.extension}' || (ext == '.zip' && Backup.inspect(path) != null)) return ImportKind.backup;
  if (const ['.zip', '.json', '.txt'].contains(ext)) {
    try {
      if (readSocialExport(path).any((e) => e.platform != SocialPlatform.other)) return ImportKind.socialExport;
    } catch (_) {}
    if (ext == '.zip' && zipMediaCount(path) > 0) return ImportKind.musicZip;
  }
  return ImportKind.unknown;
}
