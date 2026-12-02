import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Exécution d'un processus (injectable pour les tests) : (code, stdout, stderr).
typedef ProcessRun = Future<(int, String, String)> Function(String exe, List<String> args);

Future<(int, String, String)> _run(String exe, List<String> args) async {
  final r = await Process.run(exe, args, stdoutEncoding: utf8, stderrEncoding: utf8);
  return (r.exitCode, r.stdout as String, r.stderr as String);
}

/// Informations d'un lien avant téléchargement.
class MediaProbe {
  const MediaProbe({required this.title, this.artist, this.bytes, this.duration, this.thumbnail});
  final String title;
  final String? artist;

  /// Taille estimée du fichier audio (null si inconnue).
  final int? bytes;
  final Duration? duration;
  final String? thumbnail;

  /// Taille pour la vérification d'espace : réelle, sinon ~256 kb/s, sinon 8 Mo.
  int get estimatedBytes => bytes ?? (duration != null ? (duration!.inSeconds * 32000) : 8 * 1024 * 1024);
}

class DownloadException implements Exception {
  DownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Téléchargement audio pour usage personnel avec yt-dlp (outil libre installé
/// par FLŌ sur le PC). Seul le son est gardé ; aucune conversion nécessaire,
/// FLŌ lit directement M4A, WebM/Opus et MP4.
class AudioDownloader {
  AudioDownloader({required this.toolsDir, ProcessRun? run, this.cookiesBrowser = ''}) : _run_ = run ?? _run;

  final String toolsDir;
  final ProcessRun _run_;
  String cookiesBrowser;

  static bool get supported => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  String get executable => p.join(toolsDir, Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp');
  bool get installed => File(executable).existsSync();

  static Uri get releaseUrl => Uri.parse(Platform.isWindows
      ? 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe'
      : Platform.isMacOS
          ? 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos'
          : 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux');

  /// Télécharge l'exécutable officiel depuis GitHub (une fois), puis le tient à jour.
  Future<void> install() async {
    Directory(toolsDir).createSync(recursive: true);
    final client = HttpClient();
    try {
      final req = await client.getUrl(releaseUrl);
      final res = await req.close();
      if (res.statusCode != 200) throw DownloadException('Téléchargement de yt-dlp impossible (HTTP ${res.statusCode})');
      final tmp = File('$executable.part');
      await res.pipe(tmp.openWrite());
      if (tmp.lengthSync() < 1000000) throw DownloadException('Fichier yt-dlp incomplet');
      tmp.renameSync(executable);
      if (!Platform.isWindows) await Process.run('chmod', ['+x', executable]);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> update() async {
    if (!installed) return install();
    await _run_(executable, ['-U']);
  }

  List<String> _common({bool cookies = true}) => [
        '--no-playlist',
        '--no-warnings',
        '-f',
        'ba[ext=m4a]/ba/b',
        if (cookies && cookiesBrowser.isNotEmpty) ...['--cookies-from-browser', cookiesBrowser],
      ];

  /// Lance yt-dlp ; si les cookies du navigateur sont illisibles (Chrome les
  /// verrouille souvent), recommence sans eux.
  Future<(int, String, String)> _yt(List<String> args) async {
    var res = await _run_(executable, [..._common(), ...args]);
    if (res.$1 != 0 && cookiesBrowser.isNotEmpty && res.$3.toLowerCase().contains('cookie')) {
      res = await _run_(executable, [..._common(cookies: false), ...args]);
    }
    return res;
  }

  /// Titre, artiste, durée et taille estimée, sans rien télécharger.
  Future<MediaProbe> probe(String url) async {
    final (code, out, err) = await _yt(['-j', url]);
    if (code != 0) throw DownloadException(_reason(err));
    final json = jsonDecode(out.trim().split('\n').last) as Map<String, dynamic>;
    final size = (json['filesize'] ?? json['filesize_approx']) as num?;
    final dur = json['duration'] as num?;
    return MediaProbe(
      title: (json['track'] ?? json['title'] ?? 'Sans titre') as String,
      artist: (json['artist'] ?? json['creator'] ?? json['uploader']) as String?,
      bytes: size?.toInt(),
      duration: dur == null ? null : Duration(milliseconds: (dur * 1000).round()),
      thumbnail: json['thumbnail'] as String?,
    );
  }

  /// Télécharge le son de [url] dans [dir] et retourne le chemin du fichier.
  Future<String> download(String url, String dir) async {
    Directory(dir).createSync(recursive: true);
    final (code, out, err) = await _yt([
      // Miniature à côté du fichier (pochette lue par FLŌ) ; pas besoin de ffmpeg.
      '--write-thumbnail',
      '--no-overwrites',
      '-o',
      p.join(dir, '%(artist,creator,uploader)s - %(track,title)s [%(id)s].%(ext)s'),
      '--print',
      'after_move:filepath',
      url,
    ]);
    if (code != 0) throw DownloadException(_reason(err));
    final path = out.trim().split('\n').where((l) => l.trim().isNotEmpty).lastOrNull?.trim();
    if (path == null || !File(path).existsSync()) throw DownloadException('Fichier téléchargé introuvable');
    return path;
  }

  static String _reason(String stderr) {
    final line = stderr.split('\n').lastWhere((l) => l.contains('ERROR'), orElse: () => stderr.trim().split('\n').last);
    final msg = line.replaceFirst(RegExp(r'^ERROR:\s*(\[[^\]]+\]\s*)?'), '').trim();
    if (msg.contains('Private') || msg.contains('private') || msg.contains('login')) return 'Vidéo privée : choisis ton navigateur connecté dans Réglages';
    if (msg.contains('unavailable') || msg.contains('removed') || msg.contains('404')) return 'Vidéo supprimée ou indisponible';
    if (msg.contains('Sign in to confirm') || msg.contains('bot')) return 'YouTube demande une connexion : choisis ton navigateur connecté dans Réglages';
    return msg.isEmpty ? 'Erreur inconnue' : (msg.length > 140 ? '${msg.substring(0, 140)}…' : msg);
  }
}
