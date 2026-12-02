import 'dart:io';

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

/// Télécharge [url] dans [dest] (fichier temporaire puis renommage).
Future<void> downloadFile(String url, String dest) async {
  final client = HttpClient()..userAgent = desktopUserAgent;
  final part = File('$dest.part');
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('Referer', 'https://www.tiktok.com/');
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    final sink = part.openWrite();
    await res.pipe(sink);
    await part.rename(dest);
  } finally {
    client.close();
    if (part.existsSync()) part.deleteSync();
  }
}
