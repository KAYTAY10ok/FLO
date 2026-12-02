import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Formats acceptés. Les conteneurs vidéo sont lus en audio seul
/// (« extraire le son d'un fichier vidéo autorisé »).
const audioExtensions = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'oga', 'opus', 'aiff', 'aif', 'aifc', 'ape', 'wma', 'alac', 'caf'};
const videoExtensions = {'mp4', 'm4v', 'mov', 'mkv', 'webm'};

bool isSupportedMedia(String path) {
  final ext = p.extension(path).toLowerCase().replaceFirst('.', '');
  return audioExtensions.contains(ext) || videoExtensions.contains(ext);
}

/// Résultat brut de l'analyse d'un fichier (transférable entre isolates).
class ScannedFile {
  ScannedFile({
    required this.path,
    required this.title,
    this.artist = '',
    this.album = '',
    this.albumArtist = '',
    this.genre = '',
    this.year,
    this.trackNumber,
    this.discNumber,
    this.durationMs = 0,
    this.artwork,
    this.fileSize = 0,
    this.format = '',
    this.bitrate,
    this.sampleRate,
    this.lyrics,
  });
  final String path;
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final String genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int durationMs;
  final String? artwork;
  final int fileSize;
  final String format;
  final int? bitrate;
  final int? sampleRate;
  final String? lyrics;
}

/// Liste récursivement les fichiers pris en charge d'un dossier.
List<String> listMediaFiles(String folder) {
  final dir = Directory(folder);
  if (!dir.existsSync()) return const [];
  final out = <String>[];
  try {
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is File && isSupportedMedia(e.path) && !p.basename(e.path).startsWith('.')) out.add(e.path);
    }
  } on FileSystemException {
    // Dossier partiellement inaccessible : on garde ce qui a été trouvé.
  }
  out.sort();
  return out;
}

/// Analyse un lot de fichiers dans un isolate séparé (l'interface reste fluide).
Future<List<ScannedFile>> scanFiles(List<String> paths, String artworkDir) =>
    Isolate.run(() => [for (final path in paths) scanFile(path, artworkDir)]);

ScannedFile scanFile(String path, String artworkDir) {
  final file = File(path);
  final ext = p.extension(path).toLowerCase().replaceFirst('.', '');
  final size = file.existsSync() ? file.lengthSync() : 0;
  final fallback = _fromFilename(p.basenameWithoutExtension(path));
  String? sidecar;
  // Pochette à côté du fichier (ex. miniature enregistrée par yt-dlp).
  String? sidecarArt;
  for (final ext in const ['.jpg', '.jpeg', '.png', '.webp']) {
    final img = File(p.setExtension(path, ext));
    if (img.existsSync()) {
      try {
        final bytes = img.readAsBytesSync();
        final name = '${sha1.convert(bytes)}$ext';
        final out = File(p.join(artworkDir, name));
        if (!out.existsSync()) out.writeAsBytesSync(bytes);
        sidecarArt = name;
      } catch (_) {}
      break;
    }
  }
  final lrc = File(p.setExtension(path, '.lrc'));
  if (lrc.existsSync()) {
    try {
      sidecar = lrc.readAsStringSync();
    } catch (_) {}
  }
  try {
    final m = readMetadata(file, getImage: true);
    String? art;
    if (m.pictures.isNotEmpty) {
      final pic = m.pictures.firstWhere((x) => x.pictureType == PictureType.coverFront, orElse: () => m.pictures.first);
      final hash = sha1.convert(pic.bytes).toString();
      final extArt = pic.mimetype.contains('png') ? 'png' : 'jpg';
      art = '$hash.$extArt';
      final out = File(p.join(artworkDir, art));
      if (!out.existsSync()) out.writeAsBytesSync(pic.bytes);
    }
    String clean(String? s) => (s ?? '').replaceAll('\u0000', '').trim();
    final title = clean(m.title);
    return ScannedFile(
      path: path,
      title: title.isNotEmpty ? title : fallback.$2,
      artist: clean(m.artist).isNotEmpty ? clean(m.artist) : fallback.$1,
      album: clean(m.album),
      albumArtist: clean(m.albumArtist),
      genre: m.genres.isEmpty ? '' : clean(m.genres.first),
      year: m.year?.year,
      trackNumber: m.trackNumber,
      discNumber: m.discNumber,
      durationMs: m.duration?.inMilliseconds ?? 0,
      artwork: art ?? sidecarArt,
      fileSize: size,
      format: ext,
      bitrate: m.bitrate,
      sampleRate: m.sampleRate,
      lyrics: sidecar ?? (clean(m.lyrics).isEmpty ? null : m.lyrics),
    );
  } catch (_) {
    // Format sans tags lisibles (AAC brut, WMA, vidéo…) : nom de fichier.
    return ScannedFile(
      path: path,
      title: fallback.$2,
      artist: fallback.$1,
      fileSize: size,
      format: ext,
      lyrics: sidecar,
      artwork: sidecarArt,
    );
  }
}

/// « 01 - Artiste - Titre » → (Artiste, Titre).
(String, String) _fromFilename(String name) {
  var n = name.replaceAll('_', ' ').trim();
  // « Artiste - Titre [identifiant] » (téléchargements) : on retire l'identifiant.
  n = n.replaceFirst(RegExp(r'\s*\[[A-Za-z0-9_-]{6,}\]$'), '');
  n = n.replaceFirst(RegExp(r'^\d{1,3}\s*[-.)]\s*'), '');
  final parts = n.split(RegExp(r'\s+[-–—]\s+'));
  if (parts.length >= 2) return (parts.first.trim(), parts.sublist(1).join(' - ').trim());
  return ('', n);
}

/// Copie un fichier dans le dossier géré par FLŌ, sans écraser un fichier existant.
String copyIntoLibrary(String source, String musicDir) {
  final base = p.basenameWithoutExtension(source);
  final ext = p.extension(source);
  var target = p.join(musicDir, '$base$ext');
  var i = 1;
  while (File(target).existsSync()) {
    if (File(target).lengthSync() == File(source).lengthSync()) return target; // déjà copié
    target = p.join(musicDir, '$base ($i)$ext');
    i++;
  }
  File(source).copySync(target);
  return target;
}
