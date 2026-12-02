import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'downloader.dart';
import 'library.dart';
import 'link_preview.dart';
import 'models.dart';
import 'settings.dart';
import 'smart_import.dart';
import 'social_export.dart';
import 'storage.dart';
import 'youtube.dart';

/// Connexion Google (fournie par la plateforme) : client et jetons.
typedef YouTubeSignIn = Future<(YouTubeClient, YouTubeTokens)> Function();

/// Comptes connectés (YouTube, TikTok), favoris proposés et téléchargements.
class AccountsService extends ChangeNotifier {
  AccountsService({
    required this.library,
    required this.settings,
    this.downloader,
    this.signIn,
    this.youtubeClient,
    this.previewGet,
  });

  final Library library;
  final Settings settings;

  /// Null sur iPhone (yt-dlp ne tourne que sur ordinateur).
  final AudioDownloader? downloader;
  final YouTubeSignIn? signIn;
  final YouTubeClient Function()? youtubeClient;
  final HttpGet? previewGet;

  final _queue = <int>[];
  bool _working = false;
  final syncing = <int>{};
  String? lastError;

  List<Account> get accounts => library.db.accounts();
  bool get canDownload => downloader != null;
  bool get downloading => _working;
  int get queued => _queue.length;

  /// Favoris proposés (pas encore dans FLŌ ni ailleurs), du plus récent au plus ancien.
  List<Find> suggestions({int? accountId}) =>
      library.finds.where((f) => !f.found && (accountId == null || f.accountId == accountId)).toList();

  int favoritesOf(Account a) => library.finds.where((f) => f.accountId == a.id).length;

  // -------------------------------------------------------------- YouTube

  Future<Account> connectYouTube() async {
    final s = signIn;
    if (s == null) throw YouTubeAuthException('Connexion YouTube indisponible');
    final (client, tokens) = await s();
    final (name, avatar) = await client.profile(tokens);
    final existing = accounts.where((a) => a.platform == SocialPlatform.youtube && a.name == name).firstOrNull;
    final id = existing?.id ?? library.db.createAccount(SocialPlatform.youtube, name, avatar: avatar, auth: tokens.encode());
    if (existing != null) library.db.updateAccount(id, avatar: avatar, auth: tokens.encode());
    notifyListeners();
    final account = accounts.firstWhere((a) => a.id == id);
    await sync(account);
    return account;
  }

  // --------------------------------------------------------------- TikTok

  /// « Connecte » un compte TikTok à partir de son export de données officiel :
  /// les [limit] favoris les plus récents sont proposés, avec miniature et légende.
  Future<Account> addTikTokFromExport(String name, String exportPath, {int? limit = 100, Set<FindKind>? kinds}) async {
    final all = readSocialExport(exportPath).where((e) => e.platform == SocialPlatform.tiktok);
    final picked = all.where((e) => kinds == null || kinds.contains(e.kind)).toList();
    final id = library.db.createAccount(SocialPlatform.tiktok, name.trim().isEmpty ? 'TikTok' : name.trim());
    library.db.updateAccount(id, syncedAt: DateTime.now());
    library.addFinds([
      for (final e in picked) FindEntry(url: e.url, kind: e.kind, date: e.date, title: e.title, accountId: id),
    ], limit: limit);
    notifyListeners();
    unawaited(fetchMissingPreviews(accountId: id));
    final account = accounts.firstWhere((a) => a.id == id);
    _autoDownload(account.id);
    return account;
  }

  /// Miniatures et légendes des favoris qui n'en ont pas encore.
  Future<void> fetchMissingPreviews({int? accountId}) async {
    final todo = library.finds
        .where((f) => f.thumbnail == null && f.caption == null && (accountId == null || f.accountId == accountId))
        .where((f) => detectPlatform(f.url) == SocialPlatform.tiktok || detectPlatform(f.url) == SocialPlatform.youtube)
        .toList();
    if (todo.isEmpty) return;
    await library.fetchPreviews(todo, get: previewGet, pause: previewGet == null ? const Duration(milliseconds: 250) : Duration.zero);
    notifyListeners();
  }

  // ---------------------------------------------------------- Synchronisation

  Future<void> sync(Account a) async {
    if (a.platform != SocialPlatform.youtube || a.auth == null) return;
    final factory = youtubeClient;
    if (factory == null) return;
    syncing.add(a.id);
    notifyListeners();
    try {
      final client = factory();
      var tokens = YouTubeTokens.decode(a.auth!);
      if (tokens.expired) {
        tokens = await client.refresh(tokens);
        library.db.updateAccount(a.id, auth: tokens.encode());
      }
      final liked = await client.likedVideos(tokens, max: 200, accountId: a.id);
      library.addFinds(liked);
      library.db.updateAccount(a.id, syncedAt: DateTime.now());
      lastError = null;
      _autoDownload(a.id);
    } catch (e) {
      lastError = '${a.name} : $e';
    } finally {
      syncing.remove(a.id);
      notifyListeners();
    }
  }

  Future<void> syncAll() async {
    for (final a in accounts) {
      await sync(a);
    }
  }

  void removeAccount(Account a) {
    library.db.deleteAccount(a.id);
    library.reload();
    notifyListeners();
  }

  // ---------------------------------------------------------- Téléchargements

  void _autoDownload(int accountId) {
    if (settings.autoDownload && canDownload) enqueue(suggestions(accountId: accountId));
  }

  /// Met des favoris dans la file de téléchargement (PC).
  void enqueue(Iterable<Find> finds) {
    if (!canDownload) return;
    for (final f in finds) {
      if (f.found || _queue.contains(f.id)) continue;
      _queue.add(f.id);
      library.db.setFindDownload(f.id, 'queued');
    }
    library.reload();
    notifyListeners();
    unawaited(_process());
  }

  void cancelQueue() {
    for (final id in _queue) {
      library.db.setFindDownload(id, null);
    }
    _queue.clear();
    library.reload();
    notifyListeners();
  }

  Future<void> _process() async {
    final d = downloader;
    if (_working || d == null) return;
    _working = true;
    notifyListeners();
    try {
      if (!d.installed) await d.install();
      d.cookiesBrowser = settings.cookiesBrowser;
      while (_queue.isNotEmpty) {
        final id = _queue.removeAt(0);
        final f = library.finds.where((x) => x.id == id).firstOrNull;
        if (f == null || f.found) continue;
        library.db.setFindDownload(id, 'running');
        notifyListeners();
        try {
          await _downloadOne(d, f);
          library.db.setFindDownload(id, null);
        } on DownloadException catch (e) {
          library.db.setFindDownload(id, 'failed:${e.message}');
          if (e.message.startsWith('Limite')) {
            // Plus de place : on arrête la file, l'utilisateur est prévenu.
            lastError = e.message;
            for (final rest in _queue) {
              library.db.setFindDownload(rest, null);
            }
            _queue.clear();
          }
        }
        library.reload();
        notifyListeners();
      }
    } catch (e) {
      lastError = '$e';
    } finally {
      _working = false;
      notifyListeners();
    }
  }

  Future<void> _downloadOne(AudioDownloader d, Find f) async {
    final probe = await d.probe(f.url);
    // Espace : limite FLŌ et 1 Go toujours libre.
    final need = probe.estimatedBytes;
    final limit = library.storageLimitBytes;
    if (limit != null && library.libraryUsedBytes + need > limit) {
      throw DownloadException('Limite d\'espace atteinte (${(limit / 1073741824).round()} Go)');
    }
    final free = await freeDiskSpace(library.paths.musicDir.path);
    if (free != null && free - need < minDeviceFreeBytes) throw DownloadException('Limite : espace insuffisant sur l\'appareil');

    final path = await d.download(f.url, library.paths.musicDir.path);
    await library.importPaths([path], mode: ImportMode.reference);
    final track = library.allTracks.where((t) => library.paths.resolve(t.path) == path).firstOrNull;
    if (track != null) library.linkFind(f, track);
    _copyToSyncFolder(path);
  }

  /// Copie aussi le fichier (et sa miniature) dans le dossier de synchronisation
  /// (ex. iCloud Drive), d'où FLŌ iPhone peut l'importer.
  void _copyToSyncFolder(String path) {
    final dir = settings.syncFolder;
    if (dir.isEmpty) return;
    try {
      Directory(dir).createSync(recursive: true);
      for (final ext in ['', '.jpg', '.webp', '.png']) {
        final src = File(ext.isEmpty ? path : p.setExtension(path, ext));
        if (src.existsSync()) src.copySync(p.join(dir, p.basename(src.path)));
      }
    } catch (e) {
      debugPrint('Copie vers le dossier de synchronisation impossible : $e');
    }
  }
}
