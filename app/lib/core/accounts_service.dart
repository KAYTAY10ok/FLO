import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'downloader.dart';
import 'http_util.dart' as http;
import 'library.dart';
import 'link_preview.dart';
import 'models.dart';
import 'settings.dart';
import 'smart_import.dart';
import 'storage.dart';
import 'tiktok.dart';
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
    this.tiktok,
    this.fetchBytes = http.fetchBytes,
    this.downloadFile = http.downloadFile,
  });

  final Library library;
  final Settings settings;

  /// Null sur iPhone (yt-dlp ne tourne que sur ordinateur).
  final AudioDownloader? downloader;
  final YouTubeSignIn? signIn;
  final YouTubeClient Function()? youtubeClient;
  final HttpGet? previewGet;

  /// Site TikTok avec la session du compte (vue web cachée) ; null si indisponible.
  final TikTokBridge? tiktok;
  final Future<List<int>?> Function(String url) fetchBytes;
  final Future<void> Function(String url, String dest) downloadFile;

  /// Avancement de la synchronisation TikTok : id du compte → sons trouvés.
  final syncProgress = <int, int>{};

  /// Téléchargement des sons en ligne : id du titre → `queued`, `running`, `failed:raison`.
  final cloudDownloads = <int, String>{};
  final _cloudQueue = <int>[];
  bool _cloudWorking = false;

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

  int favoritesOf(Account a) =>
      a.platform == SocialPlatform.tiktok ? library.cloudTracksOf(a.id).length : library.finds.where((f) => f.accountId == a.id).length;

  /// Sons favoris d'un compte TikTok (en ligne ou déjà téléchargés), dans l'ordre.
  List<Track> soundsOf(Account a) => library.cloudTracksOf(a.id);

  String playlistName(Account a) => 'Favoris TikTok · ${a.name}';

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

  /// Connexion TikTok faite dans l'app : [session] = cookies du compte.
  /// Le profil puis les sons favoris sont récupérés en arrière-plan.
  Future<Account> connectTikTok(String session, {TikTokProfile? profile}) async {
    final bridge = tiktok;
    if (bridge == null) throw TikTokException('TikTok indisponible sur cet appareil');
    final who = profile ?? await bridge.profile(session);
    final name = '@${who.uniqueId}';
    final existing = accounts.where((a) => a.platform == SocialPlatform.tiktok && a.name == name).firstOrNull;
    final id = existing?.id ?? library.db.createAccount(SocialPlatform.tiktok, name, avatar: who.avatar, auth: _tiktokAuth(session, who));
    if (existing != null) library.db.updateAccount(id, avatar: who.avatar, auth: _tiktokAuth(session, who));
    notifyListeners();
    final account = accounts.firstWhere((a) => a.id == id);
    await sync(account);
    return accounts.firstWhere((a) => a.id == id);
  }

  static String _tiktokAuth(String session, TikTokProfile who) =>
      jsonEncode({'session': session, 'uniqueId': who.uniqueId, 'nickname': who.nickname, 'secUid': who.secUid});

  Future<void> _syncTikTok(Account a) async {
    final bridge = tiktok;
    if (bridge == null || a.auth == null) return;
    final auth = jsonDecode(a.auth!) as Map<String, Object?>;
    final session = auth['session'] as String;
    final who = TikTokProfile(uniqueId: auth['uniqueId'] as String, nickname: (auth['nickname'] as String?) ?? '', secUid: auth['secUid'] as String?);
    syncProgress[a.id] = 0;
    final sounds = await bridge.favoriteSounds(session, who, progress: (n) {
      syncProgress[a.id] = n;
      notifyListeners();
    });
    final ids = await library.addCloudSounds(sounds, accountId: a.id, fetchBytes: fetchBytes);
    if (sounds.isNotEmpty) library.pruneCloud(a.id, ids.toSet());
    library.syncPlaylist(playlistName(a), ids);
    library.db.updateAccount(a.id, syncedAt: DateTime.now());
    unawaited(_resolveMissing(a));
  }

  String? _sessionOf(int? accountId) {
    final a = accounts.where((x) => x.id == accountId && x.platform == SocialPlatform.tiktok).firstOrNull ??
        accounts.where((x) => x.platform == SocialPlatform.tiktok && x.auth != null).firstOrNull;
    if (a?.auth == null) return null;
    return (jsonDecode(a!.auth!) as Map)['session'] as String?;
  }

  /// Relit sur sa page TikTok le lien audio d'un son (absent ou expiré).
  Future<bool> refreshSound(Track t) async {
    final bridge = tiktok;
    final c = library.cloudOf(t.id);
    if (bridge == null || c == null || c.platform != 'tiktok') return false;
    final session = _sessionOf(c.accountId);
    if (session == null) return false;
    try {
      final s = await bridge.soundFromLink(session, c.pageUrl ?? 'https://www.tiktok.com/music/son-${c.remoteId}');
      if (s?.playUrl == null) return false;
      library.db.upsertCloud(t.id, platform: 'tiktok', remoteId: c.remoteId, url: s!.playUrl, accountId: c.accountId, position: c.position);
      library.reload();
      return true;
    } catch (e) {
      debugPrint('Lien du son ${c.remoteId} : $e');
      return false;
    }
  }

  /// Après une synchronisation : liens audio manquants relus en arrière-plan.
  Future<void> _resolveMissing(Account a, {int max = 60}) async {
    final todo = soundsOf(a).where((t) => library.isCloud(t) && library.playable(t).isEmpty).take(max).toList();
    for (final t in todo) {
      await refreshSound(t);
      notifyListeners();
    }
  }

  /// Ajoute un son à partir d'un lien TikTok (page de son ou vidéo).
  Future<Track?> addTikTokLink(Account a, String url) async {
    final bridge = tiktok;
    if (bridge == null || a.auth == null) return null;
    final session = (jsonDecode(a.auth!) as Map)['session'] as String;
    final sound = await bridge.soundFromLink(session, url);
    if (sound == null) return null;
    final current = soundsOf(a);
    final ids = await library.addCloudSounds([sound], accountId: a.id, fetchBytes: fetchBytes);
    // Placé en tête des favoris du compte.
    final order = [ids.first, ...current.map((t) => t.id).where((id) => id != ids.first)];
    for (final (i, id) in order.indexed) {
      final c = library.cloudOf(id);
      if (c != null) library.db.upsertCloud(id, platform: c.platform, remoteId: c.remoteId, accountId: a.id, position: i);
    }
    library.reload();
    library.syncPlaylist(playlistName(a), order);
    notifyListeners();
    return library.byId(ids.first);
  }

  // ---------------------------------------------------- Sons hors ligne

  /// Espace estimé pour télécharger ces sons.
  int estimateBytes(Iterable<Track> tracks) =>
      tracks.where(library.isCloud).fold(0, (sum, t) => sum + (t.durationMs > 0 ? t.durationMs ~/ 1000 * 16000 + 32000 : 1024 * 1024));

  /// Télécharge les sons en ligne pour l'écoute hors ligne (iPhone et PC).
  void downloadSounds(Iterable<Track> tracks) {
    for (final t in tracks) {
      if (!library.isCloud(t) || _cloudQueue.contains(t.id) || cloudDownloads[t.id] == 'running') continue;
      _cloudQueue.add(t.id);
      cloudDownloads[t.id] = 'queued';
    }
    notifyListeners();
    unawaited(_processCloud());
  }

  int get cloudQueued => _cloudQueue.length + (_cloudWorking ? 1 : 0);

  void cancelSoundDownloads() {
    for (final id in _cloudQueue) {
      cloudDownloads.remove(id);
    }
    _cloudQueue.clear();
    notifyListeners();
  }

  Future<void> _processCloud() async {
    if (_cloudWorking) return;
    _cloudWorking = true;
    notifyListeners();
    try {
      while (_cloudQueue.isNotEmpty) {
        final id = _cloudQueue.removeAt(0);
        final t = library.byId(id);
        if (t == null || !library.isCloud(t)) {
          cloudDownloads.remove(id);
          continue;
        }
        cloudDownloads[id] = 'running';
        notifyListeners();
        try {
          await _downloadSound(t);
          cloudDownloads.remove(id);
        } on DownloadException catch (e) {
          cloudDownloads[id] = 'failed:${e.message}';
          if (e.message.startsWith('Limite')) {
            lastError = e.message;
            cancelSoundDownloads();
          }
        } catch (e) {
          cloudDownloads[id] = 'failed:$e';
        }
        notifyListeners();
      }
    } finally {
      _cloudWorking = false;
      notifyListeners();
    }
  }

  Future<void> _downloadSound(Track t) async {
    final url = library.cloudOf(t.id)?.url;
    if (url == null || url.isEmpty) throw DownloadException('Lien audio indisponible : synchronise le compte');
    final need = estimateBytes([t]);
    final limit = library.storageLimitBytes;
    if (limit != null && library.libraryUsedBytes + need > limit) {
      throw DownloadException('Limite d\'espace atteinte (${(limit / 1073741824).round()} Go)');
    }
    final free = await freeDiskSpace(library.paths.musicDir.path);
    if (free != null && free - need < minDeviceFreeBytes) throw DownloadException('Limite : espace insuffisant sur l\'appareil');

    final ext = url.toLowerCase().contains('.m4a') ? '.m4a' : '.mp3';
    final remote = library.cloudOf(t.id)!.remoteId;
    final base = _safeName('${t.artist.isNotEmpty ? '${t.artist} - ' : ''}${t.title}');
    final dest = p.join(library.paths.musicDir.path, '$base [tiktok-$remote]$ext');
    await downloadFile(url, dest);
    library.attachDownloadedFile(t, dest);
    _copyToSyncFolder(dest);
  }

  static String _safeName(String s) {
    final clean = s.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length > 120 ? clean.substring(0, 120).trim() : (clean.isEmpty ? 'Son TikTok' : clean);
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
    if (a.platform == SocialPlatform.tiktok) {
      if (tiktok == null || a.auth == null) return;
      syncing.add(a.id);
      notifyListeners();
      try {
        await _syncTikTok(a);
        lastError = null;
      } catch (e) {
        lastError = '${a.name} : $e';
      } finally {
        syncing.remove(a.id);
        syncProgress.remove(a.id);
        notifyListeners();
      }
      return;
    }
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
    // Sons encore en ligne de ce compte : retirés ; les sons téléchargés restent.
    library.remove(library.cloudTracksOf(a.id).where(library.isCloud));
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
