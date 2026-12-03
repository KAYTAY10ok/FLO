import 'dart:io';

import 'audio_check.dart';
import 'web_agent.dart';

/// Octets d'une ressource (image d'un son…), ou null.
Future<List<int>?> fetchBytes(String url) async {
  final client = HttpClient()..userAgent = desktopUserAgent;
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('Referer', 'https://www.tiktok.com/');
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) return null;
    final out = <int>[];
    await for (final chunk in res) {
      out.addAll(chunk);
    }
    return out;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Le serveur a répondu autre chose qu'un son (page d'erreur, lien expiré…).
class NotAudioException implements Exception {
  NotAudioException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Télécharge [url] dans [dest] (fichier temporaire puis renommage) avec les
/// en-têtes d'une page TikTok (et [headers], ex. cookies de la session).
/// Vérifie que c'est bien de l'audio : sinon le fichier est supprimé.
Future<void> downloadFile(String url, String dest, {Map<String, String>? headers}) async {
  final client = HttpClient()..userAgent = desktopUserAgent;
  final part = File('$dest.part');
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('Referer', 'https://www.tiktok.com/');
    req.headers.set('Origin', 'https://www.tiktok.com');
    req.headers.set('Accept', '*/*');
    req.headers.set('Range', 'bytes=0-');
    headers?.forEach(req.headers.set);
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200 && res.statusCode != 206) throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    final sink = part.openWrite();
    await res.pipe(sink);
    final head = await _head(part);
    if (!isAudioFile(head)) {
      throw NotAudioException('TikTok a renvoyé autre chose qu\'un son (${res.headers.contentType?.mimeType ?? 'type inconnu'})');
    }
    await part.rename(dest);
  } finally {
    client.close();
    if (part.existsSync()) part.deleteSync();
  }
}

Future<List<int>> _head(File f) async {
  final raf = await f.open();
  try {
    return await raf.read(16);
  } finally {
    await raf.close();
  }
}

/// Télécharge un fichier quelconque (export TikTok…) avec les en-têtes donnés.
Future<void> downloadAny(String url, String dest, {Map<String, String>? headers}) async {
  final client = HttpClient()..userAgent = desktopUserAgent;
  final part = File('$dest.part');
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('Referer', 'https://www.tiktok.com/');
    headers?.forEach(req.headers.set);
    final res = await req.close().timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    await res.pipe(part.openWrite());
    await part.rename(dest);
  } finally {
    client.close();
    if (part.existsSync()) part.deleteSync();
  }
}
