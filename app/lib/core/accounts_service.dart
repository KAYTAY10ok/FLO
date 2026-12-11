import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'audio_check.dart';
import 'downloader.dart';
import 'http_util.dart' as http;
import 'library.dart';
import 'link_preview.dart';
import 'models.dart';
import 'paths.dart';
import 'settings.dart';
import 'smart_import.dart';
import 'social_export.dart';
import 'storage.dart';
import 'tiktok.dart';
import 'youtube.dart';

/// Téléchargement d'un fichier (en-têtes optionnels, ex. cookies TikTok).
typedef FileDownload = Future<void> Function(String url, String dest, {Map<String, String>? headers});

/// Ce qu'un export TikTok a donné.
class ExportReport {
  const ExportReport({required this.sounds, required this.summary, required this.videoLinks});

  /// Sons favoris ajoutés (ou en cours de lecture pour les liens courts).
  final int sounds;

  /// Ce que contient le fichier, par catégorie.
  final Map<String, int> summary;

  /// Vidéos favorites / aimées : leurs sons peuvent être ajoutés à la place.
  final List<String> videoLinks;
}

/// Résultat de l'ajout d'un lien : un titre jouable, ou un lien « à trouver ».
class LinkAdded {
  const LinkAdded(this.url, {this.track, this.find, this.error, this.retry = false});
  final String url;
  final Track? track;
  final Find? find;

  /// Pourquoi un lien TikTok n'a pas pu devenir un son jouable.
  final String? error;

  /// Échec passager (réseau, TikTok injoignable) : à retenter plus tard.
  final bool retry;
}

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
  final FileDownload downloadFile;

  /// Comptes TikTok dont le site n'affiche pas les sons favoris : l'export
  /// des données TikTok est proposé à la place.
  final needsExport = <int>{};

  /// Avancement de la synchronisation TikTok : id du compte → sons trouvés.
  final syncProgress = <int, int>{};

  /// Téléchargement des sons en ligne : id du titre → `queued`, `running`, `failed:raison`.
  final cloudDownloads = <int, String>{};
  final _cloudQueue = <int>{};
  final _cloudRunning = <int>{};
  bool _cloudWorking = false;

  final _queue = <int>[];
  bool _ytUpdated = false;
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
    var who = profile ?? await bridge.profile(session);
    // Photo et nom affiché du profil public, s'ils manquent.
    if (who.avatar == null || who.nickname.isEmpty) {
      try {
        final pub = await bridge.publicProfile(session, who.uniqueId);
        if (pub != null) {
          who = TikTokProfile(
            uniqueId: who.uniqueId,
            nickname: who.nickname.isNotEmpty ? who.nickname : pub.nickname,
            avatar: who.avatar ?? pub.avatar,
            secUid: who.secUid ?? pub.secUid,
          );
        }
      } catch (e) {
        debugPrint('Profil public TikTok : $e');
      }
    }
    // Photo gardée sur l'appareil (les liens TikTok expirent).
    final avatar = await _cacheAvatar(who.avatar);
    final name = '@${who.uniqueId}';
    final existing = accounts.where((a) => a.platform == SocialPlatform.tiktok && a.name == name).firstOrNull;
    final id = existing?.id ?? library.db.createAccount(SocialPlatform.tiktok, name, avatar: avatar, auth: _tiktokAuth(session, who));
    if (existing != null) library.db.updateAccount(id, avatar: avatar, auth: _tiktokAuth(session, who));
    notifyListeners();
    final account = accounts.firstWhere((a) => a.id == id);
    // Site sans sons favoris : la synchro demande l'export à TikTok tout de
    // suite (en arrière-plan), puis il est récupéré tout seul quand il est prêt.
    await sync(account);
    return accounts.firstWhere((a) => a.id == id);
  }

  /// Photo et nom affiché d'un compte connecté avant qu'ils soient gardés :
  /// lus une fois par session sur le profil public.
  final _profileChecked = <int>{};
  Future<void> _refreshTikTokProfile(Account a, String session, TikTokProfile who) async {
    final bridge = tiktok;
    final kept = avatarFile(a.avatar);
    final local = kept != null;
    // Photo gardée sous un ancien chemin complet (1.7.0) : nom seul, le
    // dossier de l'app changeant à chaque mise à jour sur iPhone.
    if (kept != null && a.avatar != p.basename(kept.path) && p.isWithin(library.paths.artworkDir.path, kept.path)) {
      library.db.updateAccount(a.id, avatar: p.basename(kept.path));
    }
    if (bridge == null || (local && who.nickname.isNotEmpty) || !_profileChecked.add(a.id)) return;
    try {
      final pub = await bridge.publicProfile(session, who.uniqueId);
      final avatar = local ? p.basename(kept.path) : await _cacheAvatar(pub?.avatar ?? a.avatar);
      final merged = TikTokProfile(
        uniqueId: who.uniqueId,
        nickname: who.nickname.isNotEmpty ? who.nickname : (pub?.nickname ?? ''),
        avatar: avatar,
        secUid: who.secUid ?? pub?.secUid,
      );
      if (avatar == a.avatar && merged.nickname == who.nickname) return;
      library.db.updateAccount(a.id, avatar: avatar, auth: _tiktokAuth(session, merged));
      notifyListeners();
    } catch (e) {
      debugPrint('Profil TikTok : $e');
    }
  }

  /// Photo de profil gardée par FLŌ : nom de fichier dans le dossier des
  /// pochettes (le chemin complet change à chaque mise à jour sur iPhone).
  Future<String?> _cacheAvatar(String? url) async {
    if (url == null || !url.startsWith('http')) return url;
    try {
      final bytes = await fetchBytes(url);
      if (bytes == null || bytes.length < 100) return url;
      final dir = library.paths.artworkDir..createSync(recursive: true);
      final name = 'avatar-${sha1.convert(bytes)}.jpg';
      final f = File(p.join(dir.path, name));
      if (!f.existsSync()) f.writeAsBytesSync(bytes);
      return name;
    } catch (_) {
      return url;
    }
  }

  /// Fichier de la photo de profil [avatar] (nom gardé, ou ancien chemin
  /// complet), s'il existe ; null pour un lien ou une photo absente.
  File? avatarFile(String? avatar) => avatarFileIn(library.paths, avatar);

  static File? avatarFileIn(FloPaths paths, String? avatar) {
    if (avatar == null || avatar.isEmpty || avatar.startsWith('http')) return null;
    for (final path in [paths.artworkFile(p.basename(avatar))!, avatar]) {
      final f = File(path);
      if (p.isAbsolute(path) && f.existsSync()) return f;
    }
    return null;
  }

  // ------------------------------------- Export TikTok, sans rien faire

  /// État de l'export demandé à TikTok, par compte.
  final exportState = <int, DataExportState>{};

  /// Demande ou récupération de l'export en cours (vue cachée).
  bool get exportBusy => _requesting != null || _checking != null;
  Future<DataExportState>? _requesting;
  Future<int>? _checking;

  /// État de l'export pour [a] : celui de cette session, sinon « en attente »
  /// s'il a été demandé ces 30 derniers jours, sinon null (jamais demandé).
  DataExportState? exportStateOf(Account a) {
    final known = exportState[a.id];
    if (known != null) return known;
    final requested = DateTime.fromMillisecondsSinceEpoch(settings.tiktokExportRequestedAt);
    return DateTime.now().difference(requested) < const Duration(days: 30) ? DataExportState.pending : null;
  }

  /// Demande l'export des données à TikTok (vue cachée), une fois par mois au plus.
  Future<DataExportState> requestExport(Account a) {
    final running = _requesting;
    if (running != null) return running;
    final f = _requesting = _requestExport(a).whenComplete(() {
      _requesting = null;
      notifyListeners();
    });
    notifyListeners();
    return f;
  }

  Future<DataExportState> _requestExport(Account a) async {
    final bridge = tiktok;
    final session = _sessionOf(a.id);
    if (bridge == null || session == null) return DataExportState.unsupported;
    final last = DateTime.fromMillisecondsSinceEpoch(settings.tiktokExportRequestedAt);
    if (DateTime.now().difference(last) < const Duration(days: 4)) {
      return exportState[a.id] = DataExportState.pending;
    }
    DataExportState state;
    try {
      state = await bridge.requestDataExport(session);
    } catch (e) {
      debugPrint('Demande d\'export TikTok : $e');
      state = DataExportState.failed;
    }
    if (state == DataExportState.requested || state == DataExportState.pending) {
      settings.tiktokExportRequestedAt = DateTime.now().millisecondsSinceEpoch;
    }
    exportState[a.id] = state;
    notifyListeners();
    return state;
  }

  /// Export demandé récemment : récupéré et importé s'il est prêt (vue cachée).
  Future<int> checkExport() {
    final running = _checking;
    if (running != null) return running;
    final f = _checking = _checkExport().whenComplete(() {
      _checking = null;
      notifyListeners();
    });
    notifyListeners();
    return f;
  }

  Future<int> _checkExport() async {
    final bridge = tiktok;
    final requested = DateTime.fromMillisecondsSinceEpoch(settings.tiktokExportRequestedAt);
    if (bridge == null || DateTime.now().difference(requested) > const Duration(days: 30)) return 0;
    final a = accounts.where((x) => x.platform == SocialPlatform.tiktok && x.auth != null).firstOrNull;
    final session = a == null ? null : _sessionOf(a.id);
    if (a == null || session == null) return 0;
    try {
      final (path, state) = await bridge.downloadDataExport(session, p.join(library.paths.support.path, 'exports'));
      if (path == null) {
        final waiting = state ?? DataExportState.pending;
        exportState[a.id] = waiting;
        notifyListeners();
        // TikTok ne garde le fichier que quelques jours (~4) : toujours rien
        // après 5 jours, il a pu expirer sans être récupéré → nouvelle demande
        // (sans effet si TikTok le prépare encore).
        if (waiting == DataExportState.pending && DateTime.now().difference(requested) > const Duration(days: 5)) {
          await requestExport(a);
        }
        return 0;
      }
      final report = await importTikTokExport(path, into: a);
      settings.tiktokExportRequestedAt = 0;
      exportState.remove(a.id);
      exportImported = report.sounds;
      notifyListeners();
      return report.sounds;
    } catch (e) {
      debugPrint('Récupération de l\'export TikTok : $e');
      return 0;
    }
  }

  static String _tiktokAuth(String session, TikTokProfile who) =>
      jsonEncode({'session': session, 'uniqueId': who.uniqueId, 'nickname': who.nickname, 'secUid': who.secUid});

  Future<void> _syncTikTok(Account a) async {
    final bridge = tiktok;
    if (bridge == null || a.auth == null) return;
    final auth = jsonDecode(a.auth!) as Map<String, Object?>;
    final session = auth['session'] as String;
    final who = TikTokProfile(uniqueId: auth['uniqueId'] as String, nickname: (auth['nickname'] as String?) ?? '', secUid: auth['secUid'] as String?);
    unawaited(_refreshTikTokProfile(a, session, who));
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
    autoOffline(a);
  }

  /// Garde hors ligne les N sons favoris les plus récents du compte (réglage
  /// « Sons TikTok hors ligne »), dans la limite d'espace.
  void autoOffline(Account a) {
    final n = settings.tiktokOffline;
    if (n <= 0) return;
    final todo = soundsOf(a).take(n).where((t) => library.isCloud(t) && !cloudDownloads.containsKey(t.id)).toList();
    if (todo.isNotEmpty) downloadSounds(todo);
  }

  String? _sessionOf(int? accountId) {
    final a = accounts.where((x) => x.id == accountId && x.platform == SocialPlatform.tiktok).firstOrNull ??
        accounts.where((x) => x.platform == SocialPlatform.tiktok && x.auth != null).firstOrNull;
    if (a?.auth == null) return null;
    return (jsonDecode(a!.auth!) as Map)['session'] as String?;
  }

  /// Relit sur sa page TikTok le lien audio d'un son (absent ou expiré).
  Future<bool> refreshSound(Track t, {bool urgent = false}) async {
    final bridge = tiktok;
    final c = library.cloudOf(t.id);
    if (bridge == null || c == null || c.platform != 'tiktok') return false;
    // Sans compte TikTok, la page publique du son suffit.
    final session = _sessionOf(c.accountId) ?? '';
    try {
      final s = await bridge.soundFromLink(session, c.pageUrl ?? 'https://www.tiktok.com/music/son-${c.remoteId}', urgent: urgent);
      if (s?.playUrl == null) return false;
      await library.completeCloudSound(t.id, s!, fetchBytes: fetchBytes);
      return true;
    } catch (e) {
      debugPrint('Lien du son ${c.remoteId} : $e');
      return false;
    }
  }

  /// Après une synchronisation ou un import : détails des premiers sons
  /// incomplets demandés en arrière-plan (les autres, à l'affichage).
  Future<void> _resolveMissing(Account a, {int max = 60}) async {
    wantDetails(soundsOf(a).where(library.needsDetails).take(max));
  }

  // ------------------------------------------ Détails progressifs des sons

  final _detailQueue = <int>[];
  final _detailQueued = <int>{};
  final _detailSettled = <int>{};
  bool _detailWorking = false;

  /// Nombre de sons en attente de leurs détails (nom, image, audio).
  int get detailsPending => _detailQueue.length;

  /// Demande les détails de sons incomplets (venus d'un export). [first] :
  /// en tête de file (sons affichés à l'écran, à lire en premier).
  void wantDetails(Iterable<Track> tracks, {bool first = false}) {
    if (tiktok == null) return;
    var added = false;
    for (final t in tracks) {
      if (_detailSettled.contains(t.id) || !library.needsDetails(t)) continue;
      if (first) {
        _detailQueue.remove(t.id);
        _detailQueue.insert(0, t.id);
        _detailQueued.add(t.id);
        added = true;
      } else if (_detailQueued.add(t.id)) {
        _detailQueue.add(t.id);
        added = true;
      }
    }
    if (added) unawaited(_processDetails());
  }

  Future<void> _processDetails() async {
    if (_detailWorking) return;
    _detailWorking = true;
    try {
      while (_detailQueue.isNotEmpty) {
        final batch = _detailQueue.take(12).toList();
        _detailQueue.removeRange(0, batch.length);
        final byRemote = <String, int>{};
        for (final id in batch) {
          final c = library.cloudOf(id);
          if (c != null) byRemote[c.remoteId] = id;
        }
        final pending = <Future<void>>[];
        try {
          await tiktok!.soundsByIds(_sessionOf(library.cloudOf(batch.first)?.accountId) ?? '', byRemote.keys.toList(), (s) {
            final id = byRemote[s.id];
            if (id != null) pending.add(library.completeCloudSound(id, s, fetchBytes: fetchBytes));
          });
          await Future.wait(pending);
        } catch (e) {
          debugPrint('Détails des sons TikTok : $e');
        }
        for (final id in batch) {
          _detailQueued.remove(id);
          _detailSettled.add(id); // lu (ou introuvable) : pas redemandé à chaque affichage
        }
        notifyListeners();
      }
    } finally {
      _detailWorking = false;
    }
  }

  /// Ajoute des liens collés ou partagés (texte libre).
  /// - TikTok (vidéo, son, lien court) : le son devient un titre jouable tout
  ///   de suite, avec son nom et son image, téléchargeable ensuite ;
  /// - autres liens : liste « À trouver », avec titre et miniature.
  ///
  /// Les sons trouvés sont rangés en tête de la playlist « Envoyés à FLŌ »
  /// et téléchargés pour l'écoute hors ligne ([keep]). [urgent] : demandé
  /// par l'utilisateur, passe devant les tâches TikTok de fond.
  Future<List<LinkAdded>> addLinks(String text, {bool urgent = true, bool keep = true}) async {
    final out = <LinkAdded>[];
    for (final url in extractUrls(text)) {
      String? error;
      var retry = false;
      if (detectPlatform(url) == SocialPlatform.tiktok) {
        if (tiktok == null) {
          error = 'TikTok indisponible sur cet appareil';
        } else {
          try {
            final t = await _resolveTikTok(url, urgent: urgent);
            if (t != null) {
              if (keep) keepSent([t]);
              out.add(LinkAdded(url, track: t));
              continue;
            }
            error = 'Aucun son trouvé sur cette page TikTok';
          } catch (e) {
            error = e is TikTokException ? e.message : '$e';
            retry = true;
          }
        }
      }
      library.addFinds([FindEntry(url: url, kind: FindKind.shared, date: DateTime.now())]);
      final key = canonicalUrl(url);
      final f = library.finds.where((x) => x.url == key).firstOrNull;
      if (f != null && f.caption == null && f.thumbnail == null) {
        try {
          await library.fetchPreviews([f], get: previewGet, pause: Duration.zero);
        } catch (_) {}
      }
      out.add(LinkAdded(url, find: library.finds.where((x) => x.url == key).firstOrNull, error: error, retry: retry));
    }
    notifyListeners();
    return out;
  }

  /// Playlist des sons envoyés à FLŌ (Partager › FLŌ, liens collés).
  static const sentPlaylist = 'Envoyés à FLŌ';

  /// Sons envoyés : en tête de « Envoyés à FLŌ », puis téléchargés.
  void keepSent(List<Track> tracks) {
    if (tracks.isEmpty) return;
    library.prependToPlaylist(sentPlaylist, [for (final t in tracks) t.id]);
    downloadSounds(tracks);
  }

  /// Son d'un lien TikTok, ajouté à la bibliothèque comme titre en ligne.
  Future<Track?> _resolveTikTok(String url, {int? accountId, bool urgent = false}) async {
    // Lien déjà lu (repartagé, réimporté) : le son est déjà là, sans relire TikTok.
    final key = canonicalUrl(url);
    final known = library.db.linkedTrack(key);
    final existing = known == null ? null : library.byId(known);
    if (existing != null) return existing;
    final sound = await tiktok!.soundFromLink(_sessionOf(accountId) ?? '', url, urgent: urgent);
    if (sound == null) return null;
    final ids = await library.addCloudSounds([sound], accountId: accountId, fetchBytes: fetchBytes);
    library.db.rememberLink(key, ids.first);
    return library.byId(ids.first);
  }

  /// Anciens liens TikTok « à trouver » : convertis en sons jouables
  /// (en arrière-plan). Retourne le nombre de liens convertis.
  Future<int> resolveTikTokFinds({int max = 40}) async {
    if (tiktok == null) return 0;
    final todo = library.finds.where((f) => !f.found && detectPlatform(f.url) == SocialPlatform.tiktok).take(max).toList();
    var done = 0;
    for (final f in todo) {
      try {
        final t = await _resolveTikTok(f.url, accountId: f.accountId);
        if (t != null) {
          library.linkFind(f, t);
          done++;
          notifyListeners();
        }
      } catch (e) {
        debugPrint('Lien TikTok ${f.url} : $e');
      }
    }
    return done;
  }

  /// Export de tes données TikTok : les sons favoris (« Favorite Sounds »)
  /// deviennent des sons en ligne du compte, nommés d'après leur lien,
  /// complétés (image, audio) en arrière-plan et à l'écoute. Les liens sans
  /// identifiant (liens courts) sont lus un par un en arrière-plan.
  Future<int> importFavoriteSoundsExport(String exportPath, {Account? into}) async =>
      (await importTikTokExport(exportPath, into: into)).sounds;

  /// Comme [importFavoriteSoundsExport], avec le détail de ce qui a été lu.
  /// Ce que contient l'export, sans rien importer (nombre de sons favoris…).
  ExportReport previewTikTokExport(String exportPath) {
    final all = readSocialExport(exportPath);
    final sounds = all.where((e) => e.platform == SocialPlatform.tiktok && e.kind == FindKind.sound).length;
    return ExportReport(
      sounds: sounds,
      summary: exportSummary(all),
      videoLinks: [
        for (final e in all)
          if (e.platform == SocialPlatform.tiktok && (e.kind == FindKind.favorite || e.kind == FindKind.like || e.kind == FindKind.saved)) e.url,
      ],
    );
  }

  Future<ExportReport> importTikTokExport(String exportPath, {Account? into, int? limit}) async {
    final all = readSocialExport(exportPath);
    final entries = all.where((e) => e.platform == SocialPlatform.tiktok && e.kind == FindKind.sound).toList()
      ..sort((a, b) => (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0)));
    final videos = [
      for (final e in all)
        if (e.platform == SocialPlatform.tiktok && (e.kind == FindKind.favorite || e.kind == FindKind.like || e.kind == FindKind.saved)) e.url,
    ];
    final sounds = <TikTokSound>[];
    final unnamed = <String>[];
    final seen = <String>{};
    for (final e in limit == null ? entries : entries.take(limit)) {
      final id = soundIdFromUrl(e.url);
      if (id == null) {
        unnamed.add(e.url);
        continue;
      }
      if (!seen.add(id)) continue;
      // Nom lu dans le lien s'il y en a un ; sinon complété plus tard.
      sounds.add(TikTokSound(id: id, title: tiktokSoundTitle(e.url) ?? 'Son TikTok', author: 'TikTok'));
    }
    final report = ExportReport(sounds: sounds.length + unnamed.length, summary: exportSummary(all), videoLinks: videos);
    if (report.sounds == 0) return report;
    final a = _tiktokAccount(into);
    if (sounds.isNotEmpty) {
      final ids = await library.addCloudSounds(sounds, accountId: a.id, fetchBytes: fetchBytes);
      library.syncPlaylist(playlistName(a), [...ids, ...soundsOf(a).map((t) => t.id).where((id) => !ids.contains(id))]);
    }
    library.db.updateAccount(a.id, syncedAt: DateTime.now());
    needsExport.remove(a.id);
    settings.tiktokExportImportedAt = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
    // Les plus récents d'abord ; les autres au fil de l'affichage et de l'écoute.
    unawaited(_resolveMissing(a, max: 60));
    unawaited(_addLinksToAccount(a, unnamed));
    // Et les plus récents gardés hors ligne tout de suite.
    autoOffline(a);
    return report;
  }

  // ------------------------------------------ Export TikTok automatique

  /// Dossiers où un export TikTok téléchargé arrive (Windows, Mac).
  List<Directory> get downloadFolders {
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null || Platform.isIOS || Platform.isAndroid) return const [];
    return [
      for (final name in const ['Downloads', 'Téléchargements'])
        if (Directory(p.join(home, name)).existsSync()) Directory(p.join(home, name)),
    ];
  }

  static bool looksLikeTikTokExport(String path) {
    final name = p.basename(path).toLowerCase();
    return (name.endsWith('.zip') || name.endsWith('.json') || name.endsWith('.txt')) &&
        (name.contains('tiktok') || name.contains('user_data'));
  }

  /// Cherche un nouvel export TikTok (dans [folders], par défaut le dossier
  /// Téléchargements) et l'importe sans rien demander. Retourne les sons ajoutés.
  Future<int> scanForTikTokExport({List<Directory>? folders, Duration maxAge = const Duration(days: 30)}) async {
    if (tiktok == null && folders == null) return 0;
    final seen = settings.importedExports.toSet();
    final since = DateTime.now().subtract(maxAge);
    var added = 0;
    for (final dir in folders ?? downloadFolders) {
      List<FileSystemEntity> files;
      try {
        files = dir.listSync();
      } catch (_) {
        continue;
      }
      for (final f in files.whereType<File>()) {
        if (!looksLikeTikTokExport(f.path)) continue;
        final stat = f.statSync();
        final key = '${f.path}|${stat.size}';
        if (seen.contains(key) || stat.modified.isBefore(since) || stat.size < 100) continue;
        try {
          final report = await importTikTokExport(f.path);
          added += report.sounds;
        } catch (e) {
          debugPrint('Export TikTok ${f.path} : $e');
        }
        settings.importedExports = [...settings.importedExports, key];
      }
    }
    if (added > 0) {
      lastError = null;
      exportImported = added;
      notifyListeners();
    }
    return added;
  }

  /// Sons ajoutés par le dernier export importé automatiquement (message).
  int? exportImported;

  /// Sons des vidéos favorites ou aimées (quand l'export n'a pas de sons
  /// favoris) : chaque vidéo est lue en arrière-plan et son son ajouté.
  Future<void> importVideoSounds(List<String> videoLinks, {Account? into}) => _addLinksToAccount(_tiktokAccount(into), videoLinks);

  Account _tiktokAccount(Account? into) {
    final existing = into ?? accounts.where((a) => a.platform == SocialPlatform.tiktok).firstOrNull;
    if (existing != null) return existing;
    final id = library.db.createAccount(SocialPlatform.tiktok, 'TikTok');
    return accounts.firstWhere((x) => x.id == id);
  }

  Future<void> _addLinksToAccount(Account a, List<String> links) async {
    if (links.isEmpty || tiktok == null) return;
    syncing.add(a.id);
    syncProgress[a.id] = 0;
    notifyListeners();
    try {
      for (final (i, url) in links.indexed) {
        try {
          final t = await _resolveTikTok(url, accountId: a.id);
          if (t != null) {
            final order = [...soundsOf(a).map((x) => x.id).where((id) => id != t.id), t.id];
            library.syncPlaylist(playlistName(a), order);
          }
        } catch (e) {
          debugPrint('Lien TikTok $url : $e');
        }
        syncProgress[a.id] = i + 1;
        notifyListeners();
      }
    } finally {
      syncing.remove(a.id);
      syncProgress.remove(a.id);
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
    library.db.rememberLink(canonicalUrl(url), ids.first);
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

  // ------------------------------------------------- Lecture en ligne

  /// Prépare un son en ligne pour l'écoute : son audio téléchargé dans le
  /// cache et vérifié (le lecteur ouvre ce fichier, pas le lien TikTok).
  /// Null si impossible (raison dans [lastError]).
  Future<String?> prepareCloud(Track t) async {
    try {
      return await audioFor(t);
    } catch (e) {
      lastError = '« ${t.title} » : ${e is DownloadException ? e.message : e}';
      notifyListeners();
      return null;
    }
  }

  /// Comme [prepareCloud], mais lève une [DownloadException] avec la raison
  /// (le lecteur l'affiche). Une seule préparation à la fois par son.
  Future<String> audioFor(Track t) {
    final cached = library.cachedCloudFile(t);
    if (cached != null) return Future.value(cached.path);
    final base = library.cloudCacheBase(t);
    if (base == null) return Future.error(DownloadException('Son introuvable'));
    return _preparing[t.id] ??= () async {
      try {
        library.cloudCacheDir.createSync(recursive: true);
        // Écoute demandée : passe devant les tâches TikTok de fond.
        return await _fetchAudio(t, base, urgent: true);
      } finally {
        _preparing.remove(t.id);
      }
    }();
  }

  final _preparing = <int, Future<String>>{};

  /// Récupère l'audio d'un son dans [base] + extension : lien actuel (avec les
  /// cookies TikTok), puis lien relu sur la page, puis téléchargement depuis
  /// une page TikTok. Retourne le chemin du fichier.
  Future<String> _fetchAudio(Track t, String base, {bool urgent = false}) async {
    String? lastFailure;
    Future<String?> attempt(String? url) async {
      if (url == null || url.isEmpty) return null;
      final tmp = '$base.download';
      try {
        final headers = tiktok == null ? const <String, String>{} : await tiktok!.requestHeaders(url);
        await downloadFile(url, tmp, headers: headers);
        final head = await _readHead(tmp);
        final dest = '$base${audioExtension(head)}';
        File(tmp).renameSync(dest);
        return dest;
      } catch (e) {
        lastFailure = '$e';
        final f = File(tmp);
        if (f.existsSync()) f.deleteSync();
        return null;
      }
    }

    var path = await attempt(library.cloudOf(t.id)?.url);
    // Lien absent, expiré ou refusé : relu sur la page du son, puis nouvel essai.
    if (path == null && await refreshSound(t, urgent: urgent)) path = await attempt(library.cloudOf(t.id)?.url);
    // Dernier recours : téléchargé depuis une page TikTok (cookies du site).
    final url = library.cloudOf(t.id)?.url;
    if (path == null && tiktok != null && url != null && url.isNotEmpty) {
      final bytes = await tiktok!.fetchInPage(_sessionOf(library.cloudOf(t.id)?.accountId) ?? '', url);
      if (bytes != null && isAudioFile(bytes.take(16).toList())) {
        final f = File('$base${audioExtension(bytes.take(16).toList())}')..writeAsBytesSync(bytes);
        path = f.path;
      }
    }
    if (path == null) {
      throw DownloadException(url == null || url.isEmpty ? 'Lien audio introuvable sur TikTok' : 'Son illisible depuis TikTok (${lastFailure ?? 'refusé'})');
    }
    return path;
  }

  static Future<List<int>> _readHead(String path) async {
    final raf = await File(path).open();
    try {
      return await raf.read(16);
    } finally {
      await raf.close();
    }
  }

  // ---------------------------------------------------- Sons hors ligne

  /// Espace estimé pour télécharger ces sons.
  int estimateBytes(Iterable<Track> tracks) =>
      tracks.where(library.isCloud).fold(0, (sum, t) => sum + (t.durationMs > 0 ? t.durationMs ~/ 1000 * 16000 + 32000 : 1024 * 1024));

  /// Télécharge les sons en ligne pour l'écoute hors ligne (iPhone et PC).
  /// La file est gardée dans la base : elle reprend au prochain lancement.
  void downloadSounds(Iterable<Track> tracks) {
    final added = <int>[];
    for (final t in tracks) {
      if (!library.isCloud(t) || _cloudQueue.contains(t.id) || _cloudRunning.contains(t.id)) continue;
      _cloudQueue.add(t.id);
      cloudDownloads[t.id] = 'queued';
      added.add(t.id);
    }
    if (added.isEmpty) return;
    library.db.enqueueDownloads(added);
    downloadStalled = null;
    notifyListeners();
    unawaited(_processCloud());
  }

  /// La file est en train de télécharger.
  bool get soundsDownloading => _cloudWorking;

  /// Sons en attente ou en cours de téléchargement.
  int get cloudQueued => _cloudQueue.length + _cloudRunning.length;

  /// Sons téléchargés depuis le début de la file actuelle (avancement).
  int cloudDone = 0;

  /// Raison d'un arrêt automatique (connexion perdue, plus de place) ; null sinon.
  String? downloadStalled;

  bool get downloadsPaused => settings.downloadsPaused;

  /// Téléchargements en échec (id du titre → raison).
  Map<int, String> get failedDownloads => {
        for (final e in cloudDownloads.entries)
          if (e.value.startsWith('failed:')) e.key: e.value.substring(7),
      };

  void cancelSoundDownloads() {
    for (final id in _cloudQueue) {
      cloudDownloads.remove(id);
    }
    _cloudQueue.clear();
    library.db.clearDownloadQueue();
    cloudDone = 0;
    notifyListeners();
  }

  /// Met en pause (les sons en cours se terminent) ou reprend la file.
  void pauseDownloads(bool paused) {
    settings.downloadsPaused = paused;
    if (!paused) downloadStalled = null;
    notifyListeners();
    if (!paused) unawaited(_processCloud());
  }

  /// Relance les téléchargements en échec.
  void retryFailedDownloads() {
    final ids = failedDownloads.keys.toList();
    for (final id in ids) {
      cloudDownloads.remove(id);
    }
    downloadSounds([for (final id in ids) ?library.byId(id)]);
  }

  /// Au lancement et au retour dans l'app : reprend la file gardée.
  void resumeDownloads() {
    // Connexion revenue peut-être : on retente (pas si l'espace manque).
    if (downloadStalled != null && !downloadStalled!.startsWith('Limite')) downloadStalled = null;
    if (_cloudQueue.isEmpty) {
      for (final id in library.db.downloadQueue()) {
        final t = library.byId(id);
        if (t == null || !library.isCloud(t)) {
          library.db.dequeueDownload(id);
          continue;
        }
        _cloudQueue.add(id);
        cloudDownloads[id] = 'queued';
      }
    }
    if (_cloudQueue.isNotEmpty) {
      notifyListeners();
      unawaited(_processCloud());
    }
  }

  /// Appelé quand la file démarre ou s'arrête (écran gardé allumé).
  void Function(bool busy)? onDownloading;

  /// Sons téléchargés en même temps.
  static const _parallel = 3;

  Future<void> _processCloud() async {
    if (_cloudWorking || settings.downloadsPaused) return;
    _cloudWorking = true;
    onDownloading?.call(true);
    notifyListeners();
    var failuresInRow = 0;
    try {
      while (_cloudQueue.isNotEmpty && !settings.downloadsPaused && downloadStalled == null) {
        // Par paquets : les liens audio manquants sont lus en une seule page TikTok.
        final batch = _cloudQueue.take(12).toList();
        await _prefetchLinks(batch);
        final pool = <Future<void>>[];
        for (final id in batch) {
          if (!_cloudQueue.contains(id)) continue; // annulé entre-temps
          while (_cloudRunning.length >= _parallel) {
            await Future.any(pool);
          }
          if (settings.downloadsPaused || downloadStalled != null) break;
          late final Future<void> job;
          job = _downloadCloud(id).then((ok) {
            failuresInRow = ok == null ? failuresInRow : (ok ? 0 : failuresInRow + 1);
            // Plusieurs échecs d'affilée : connexion perdue, on attend le retour.
            if (failuresInRow >= 6 && downloadStalled == null) {
              downloadStalled = 'Téléchargement interrompu : connexion à TikTok impossible';
            }
          }).whenComplete(() => pool.remove(job));
          pool.add(job);
        }
        await Future.wait(pool.toList());
      }
    } finally {
      _cloudWorking = false;
      if (_cloudQueue.isEmpty) cloudDone = 0;
      onDownloading?.call(false);
      notifyListeners();
    }
  }

  /// Télécharge un son de la file : vrai si réussi, faux si échec, null si ignoré.
  Future<bool?> _downloadCloud(int id) async {
    _cloudQueue.remove(id);
    final t = library.byId(id);
    if (t == null || !library.isCloud(t)) {
      cloudDownloads.remove(id);
      library.db.dequeueDownload(id);
      return null;
    }
    _cloudRunning.add(id);
    cloudDownloads[id] = 'running';
    notifyListeners();
    try {
      await _downloadSound(t);
      cloudDownloads.remove(id);
      cloudDone++;
      return true;
    } on DownloadException catch (e) {
      cloudDownloads[id] = 'failed:${e.message}';
      lastError = '« ${t.title} » : ${e.message}';
      if (e.message.startsWith('Limite')) {
        // Plus de place : la suite reste dans la file, en attente.
        downloadStalled = e.message;
        _cloudQueue.add(id);
        cloudDownloads[id] = 'queued';
        return null;
      }
      return false;
    } catch (e) {
      cloudDownloads[id] = 'failed:$e';
      lastError = '« ${t.title} » : téléchargement impossible ($e)';
      return false;
    } finally {
      _cloudRunning.remove(id);
      if (cloudDownloads[id] != 'queued') library.db.dequeueDownload(id);
      notifyListeners();
    }
  }

  /// Liens audio des sons qui n'en ont pas encore (venus d'un export) : lus
  /// par paquets sur une seule page TikTok plutôt qu'une page par son.
  Future<void> _prefetchLinks(List<int> ids) async {
    final bridge = tiktok;
    if (bridge == null) return;
    final byRemote = <String, int>{};
    for (final id in ids) {
      final c = library.cloudOf(id);
      if (c != null && c.platform == 'tiktok' && (c.url == null || c.url!.isEmpty) && library.cachedCloudFile(library.byId(id)!) == null) {
        byRemote[c.remoteId] = id;
      }
    }
    if (byRemote.length < 2) return; // un seul : lu au téléchargement
    final pending = <Future<void>>[];
    try {
      await bridge.soundsByIds(_sessionOf(library.cloudOf(byRemote.values.first)?.accountId) ?? '', byRemote.keys.toList(), (s) {
        final id = byRemote[s.id];
        if (id != null) pending.add(library.completeCloudSound(id, s, fetchBytes: fetchBytes));
      });
      await Future.wait(pending);
    } catch (e) {
      debugPrint('Liens audio TikTok : $e');
    }
  }

  Future<void> _downloadSound(Track t) async {
    final need = estimateBytes([t]);
    final limit = library.storageLimitBytes;
    if (limit != null && library.libraryUsedBytes + need > limit) {
      throw DownloadException('Limite d\'espace atteinte (${(limit / 1073741824).round()} Go)');
    }
    final free = await freeDiskSpace(library.paths.musicDir.path);
    if (free != null && free - need < minDeviceFreeBytes) throw DownloadException('Limite : espace insuffisant sur l\'appareil');

    // Même chemin que l'écoute : copie en cache (vérifiée), puis rangée dans la musique.
    final base = library.cloudCacheBase(t);
    if (base == null) throw DownloadException('Son introuvable');
    library.cloudCacheDir.createSync(recursive: true);
    final src = library.cachedCloudFile(t)?.path ?? await _fetchAudio(t, base);
    final remote = library.cloudOf(t.id)!.remoteId;
    final name = _safeName('${t.artist.isNotEmpty ? '${t.artist} - ' : ''}${t.title}');
    final dest = p.join(library.paths.musicDir.path, '$name [tiktok-$remote]${p.extension(src)}');
    library.paths.musicDir.createSync(recursive: true);
    try {
      // Même disque : déplacé, sans relire ni réécrire le son.
      File(src).renameSync(dest);
    } on FileSystemException {
      File(src).copySync(dest);
      try {
        File(src).deleteSync();
      } catch (_) {}
    }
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
        needsExport.remove(a.id);
        lastError = null;
      } on TikTokException catch (e) {
        if (e.noSoundsTab) {
          needsExport.add(a.id);
          // Pas demandé (ou dernier import vieux d'une semaine) : l'export est
          // demandé à TikTok tout de suite.
          final imported = DateTime.fromMillisecondsSinceEpoch(settings.tiktokExportImportedAt);
          if (exportStateOf(a) == null && DateTime.now().difference(imported) > const Duration(days: 7)) unawaited(requestExport(a));
        } else {
          lastError = '${a.name} : $e';
        }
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
      if (!d.installed) {
        await d.install();
        _ytUpdated = true;
      } else if (!_ytUpdated) {
        // yt-dlp périmé = première cause d'échec : mis à jour une fois par session.
        _ytUpdated = true;
        try {
          await d.update();
        } catch (_) {}
      }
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
