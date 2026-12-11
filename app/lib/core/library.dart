import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'database.dart';
import 'duplicates.dart';
import 'importer.dart';
import 'models.dart';
import 'paths.dart';
import 'settings.dart';
import 'link_preview.dart';
import 'smart_import.dart';
import 'smart_rules.dart';
import 'storage.dart';
import 'tiktok.dart';

/// Progression d'une tâche d'import (ImportJob du cahier).
class ImportProgress {
  ImportProgress({required this.total});
  final int total;
  int done = 0;
  int added = 0;
  int skipped = 0;
  final List<String> failures = [];
  bool cancelled = false;

  /// Liens « À trouver » associés automatiquement par cet import.
  int linkedFinds = 0;
  bool finished = false;
  double get fraction => total == 0 ? 1 : done / total;
}

/// Bibliothèque unifiée : état en mémoire + persistance SQLite.
class Library extends ChangeNotifier {
  Library(this.db, this.paths, this.settings) {
    reload();
  }

  final FloDatabase db;
  final FloPaths paths;
  final Settings settings;

  Map<int, Track> _byId = {};
  Map<int, CloudSource> _cloud = {};
  List<Track> _visible = [];
  List<Album>? _albums;
  List<Artist>? _artists;
  List<Playlist> _playlists = [];
  ImportProgress? importProgress;

  /// Titres affichés (les variantes regroupées sont masquées).
  List<Track> get tracks => _visible;
  List<Track> get allTracks => _byId.values.toList();
  List<Playlist> get playlists => _playlists;
  List<Playlist> get trash => db.playlists(trash: true);
  bool get isEmpty => _byId.isEmpty;

  /// Change à chaque mise à jour annoncée : les écrans qui calculent des
  /// listes sur des milliers de sons les gardent tant qu'il ne bouge pas.
  int get revision => _revision;
  int _revision = 0;

  @override
  void notifyListeners() {
    _revision++;
    super.notifyListeners();
  }

  Track? byId(int id) => _byId[id];
  List<Track> resolve(Iterable<int> ids) => [for (final id in ids) ?_byId[id]];

  /// Première pochette d'une liste, sans parcourir les milliers de sons d'une playlist.
  String? firstArtwork(Iterable<int> ids) {
    for (final id in ids) {
      final a = _byId[id]?.artwork;
      if (a != null) return a;
    }
    return null;
  }

  /// Variantes regroupées sous une version de référence.
  List<Track> variantsOf(int id) => _byId.values.where((t) => t.variantOf == id).toList();

  void reload() {
    db.purgeTrash();
    final all = db.allTracks();
    _byId = {for (final t in all) t.id: t};
    _cloud = db.cloudSources();
    _visible = all.where((t) => t.variantOf == null).toList();
    _albums = null;
    _artists = null;
    _playlists = db.playlists();
    notifyListeners();
  }

  void _refreshPlaylists() {
    _playlists = db.playlists();
    notifyListeners();
  }

  // ------------------------------------------------------------- Vues dérivées

  List<Album> get albums => _albums ??= () {
        final map = <String, List<Track>>{};
        for (final t in _visible) {
          if (t.album.isEmpty) continue;
          map.putIfAbsent(t.albumKey, () => []).add(t);
        }
        final list = map.entries.map((e) {
          final ts = e.value
            ..sort((a, b) {
              final d = (a.discNumber ?? 1).compareTo(b.discNumber ?? 1);
              if (d != 0) return d;
              final n = (a.trackNumber ?? 999).compareTo(b.trackNumber ?? 999);
              return n != 0 ? n : a.title.compareTo(b.title);
            });
          final f = ts.first;
          return Album(key: e.key, title: f.album, artist: f.albumArtist.isNotEmpty ? f.albumArtist : f.artist, tracks: ts);
        }).toList()
          ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        return list;
      }();

  List<Artist> get artists => _artists ??= () {
        final map = <String, List<Track>>{};
        final names = <String, String>{};
        for (final t in _visible) {
          final name = t.displayArtist;
          if (name.isEmpty) continue;
          final k = name.toLowerCase();
          names.putIfAbsent(k, () => name);
          map.putIfAbsent(k, () => []).add(t);
        }
        return map.entries.map((e) => Artist(name: names[e.key]!, tracks: e.value)).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      }();

  Album? albumOf(Track t) => albums.where((a) => a.key == t.albumKey).firstOrNull;
  Artist? artistNamed(String name) => artists.where((a) => a.name.toLowerCase() == name.toLowerCase()).firstOrNull;

  List<Track> get favorites => _visible.where((t) => t.favorite).toList();

  List<Track> get recentlyAdded => (_visible.toList()..sort((a, b) => b.addedAt.compareTo(a.addedAt))).take(20).toList();

  List<Track> get recentlyPlayed => (_visible.where((t) => t.lastPlayedAt != null).toList()
        ..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!)))
      .take(20)
      .toList();

  List<Track> smartPlaylist(SmartPlaylistKind kind) {
    final list = _visible.toList();
    switch (kind) {
      case SmartPlaylistKind.recentlyAdded:
        list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
        return list.take(50).toList();
      case SmartPlaylistKind.mostPlayed:
        return (list.where((t) => t.playCount > 0).toList()..sort((a, b) => b.playCount.compareTo(a.playCount))).take(50).toList();
      case SmartPlaylistKind.neverPlayed:
        return list.where((t) => t.playCount == 0).toList();
      case SmartPlaylistKind.forgotten:
        final limit = DateTime.now().subtract(const Duration(days: 60));
        return list.where((t) => t.playCount >= 3 && (t.lastPlayedAt?.isBefore(limit) ?? false)).toList();
      case SmartPlaylistKind.favorites:
        return favorites;
      case SmartPlaylistKind.longTracks:
        return list.where((t) => t.durationMs >= 6 * 60 * 1000).toList();
    }
  }

  // ------------------------------------------------------- Smart Import

  List<Find> get finds => db.finds();

  /// Ajoute les [limit] entrées les plus récentes (null = toutes).
  int addFinds(List<FindEntry> entries, {int? limit}) {
    final picked = limit == null ? entries : entries.take(limit).toList();
    // Liens normalisés (un son TikTok = une entrée) ; titre lu dans les liens de sons.
    final n = db.addFinds([
      for (final e in picked)
        FindEntry(
          url: canonicalUrl(e.url),
          kind: e.kind,
          date: e.date,
          title: e.title ?? tiktokSoundTitle(e.url),
          thumbnail: e.thumbnail,
          author: e.author,
          accountId: e.accountId,
        ),
    ]);
    // Déjà dans la bibliothèque : aussitôt « trouvé », rien à retélécharger.
    autoLinkFinds();
    notifyListeners();
    return n;
  }

  /// Récupère (sur demande) la légende des liens TikTok / YouTube via leur
  /// service d'aperçu public. Retourne le nombre de liens complétés.
  Future<int> fetchPreviews(Iterable<Find> finds, {HttpGet? get, Duration pause = const Duration(milliseconds: 300)}) async {
    var n = 0;
    for (final f in finds) {
      final platform = detectPlatform(f.url);
      if (platform != SocialPlatform.tiktok && platform != SocialPlatform.youtube) continue;
      final p = await fetchLinkPreview(f.url, get: get);
      if (p != null && (p.caption != null || p.author != null)) {
        db.setFindPreview(f.id, p.caption, p.author, thumbnail: p.thumbnail);
        // YouTube : « Artiste - Titre » devient le titre noté (puis association automatique).
        final song = songTitleFromPreview(platform, p);
        if (f.title == null && song != null) db.renameFind(f.id, song);
        n++;
      }
      notifyListeners();
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }
    autoLinkFinds();
    notifyListeners();
    return n;
  }

  /// Marque un lien comme disponible ailleurs (ex. Apple Music sur l'iPhone).
  void setFindExternal(Find f, String? external) {
    db.setFindExternal(f.id, external);
    notifyListeners();
  }

  void linkFind(Find f, Track? track) {
    db.linkFind(f.id, track?.id);
    notifyListeners();
  }

  void renameFind(Find f, String? title) {
    db.renameFind(f.id, title == null || title.trim().isEmpty ? null : title.trim());
    autoLinkFinds();
    notifyListeners();
  }

  /// Associe automatiquement les liens « À trouver » dont le titre noté
  /// correspond à un seul titre de la bibliothèque. Retourne le nombre associé.
  int autoLinkFinds() {
    var n = 0;
    for (final f in db.finds()) {
      if (f.found || f.external != null) continue;
      final t = matchFindToTrack(f.title, _visible);
      if (t != null) {
        db.linkFind(f.id, t.id);
        n++;
      }
    }
    if (n > 0) notifyListeners();
    return n;
  }

  void deleteFind(Find f) {
    db.deleteFind(f.id);
    notifyListeners();
  }

  // ------------------------------------------- Listes intelligentes perso

  List<SmartPlaylist> get customSmartPlaylists => db.smartPlaylists();

  SmartPlaylist? customSmartPlaylist(int id) => customSmartPlaylists.where((p) => p.id == id).firstOrNull;

  List<Track> evaluateSmart(SmartRules rules) => rules.apply(_visible);

  int createSmartPlaylist(String name, SmartRules rules) {
    final id = db.createSmartPlaylist(name, rules);
    notifyListeners();
    return id;
  }

  void updateSmartPlaylist(int id, String name, SmartRules rules) {
    db.updateSmartPlaylist(id, name, rules);
    notifyListeners();
  }

  void deleteSmartPlaylist(int id) {
    db.deleteSmartPlaylist(id);
    notifyListeners();
  }

  /// Artistes présents (pour l'éditeur de règles).
  List<String> get artistNames => artists.map((a) => a.name).toList();

  /// Genres présents, du plus fréquent au moins fréquent.
  List<String> get genres {
    final c = <String, int>{};
    for (final t in _visible) {
      if (t.genre.isNotEmpty) c[t.genre] = (c[t.genre] ?? 0) + 1;
    }
    return (c.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).map((e) => e.key).toList();
  }

  // ----------------------------------------------------------------- Import

  /// Importe des fichiers et/ou dossiers. [forceCopy] : sources temporaires
  /// (sélecteur iOS) qu'il faut obligatoirement copier.
  List<String> _expand(List<String> inputs) {
    final files = <String>[];
    for (final i in inputs) {
      if (FileSystemEntity.isDirectorySync(i)) {
        files.addAll(listMediaFiles(i));
      } else if (isSupportedMedia(i)) {
        files.add(i);
      }
    }
    return files;
  }

  /// Espace occupé par la musique stockée par FLŌ (copies et dossier Documents).
  int get libraryUsedBytes => _byId.values
      .where((t) => t.ownedCopy || t.path.startsWith('doc:'))
      .fold(0, (sum, t) => sum + t.fileSize);

  int? get storageLimitBytes => settings.storageLimitGb <= 0 ? null : settings.storageLimitGb * 1024 * 1024 * 1024;

  bool _known(String f, bool copy) {
    if (db.hasPath(paths.encode(f))) return true;
    if (!copy) return false;
    final target = File(p.join(paths.musicDir.path, p.basename(f)));
    return target.existsSync() && target.lengthSync() == File(f).lengthSync() && db.hasPath(paths.encode(target.path));
  }

  /// Prévisualise un import : nombre de fichiers, espace à copier, budget.
  Future<ImportPlan> planImport(List<String> inputs, {bool forceCopy = false, ImportMode? mode}) async {
    final copy = forceCopy || (mode ?? settings.importMode) == ImportMode.copy;
    final files = <String>[];
    final toCopy = <String, int>{};
    var known = 0;
    for (final f in _expand(inputs)) {
      if (_known(f, copy)) {
        known++;
        continue;
      }
      files.add(f);
      if (copy && !p.isWithin(paths.musicDir.path, f)) {
        try {
          toCopy[f] = File(f).lengthSync();
        } on FileSystemException {
          toCopy[f] = 0;
        }
      }
    }
    return ImportPlan(
      files: files,
      toCopy: toCopy,
      alreadyKnown: known,
      libraryUsed: libraryUsedBytes,
      limitBytes: storageLimitBytes,
      deviceFree: await freeDiskSpace(paths.musicDir.path),
    );
  }

  Future<ImportProgress> importPaths(List<String> inputs, {bool forceCopy = false, ImportMode? mode}) async {
    final files = _expand(inputs);
    final progress = ImportProgress(total: files.length);
    importProgress = progress;
    notifyListeners();

    final copy = forceCopy || (mode ?? settings.importMode) == ImportMode.copy;
    // Garde-fou : jamais au-delà de la limite réglée ni du minimum libre sur l'appareil.
    int? budget;
    if (copy) {
      final limit = storageLimitBytes;
      if (limit != null) budget = limit - libraryUsedBytes;
      final free = await freeDiskSpace(paths.musicDir.path);
      if (free != null) {
        final d = free - minDeviceFreeBytes;
        budget = budget == null || d < budget ? d : budget;
      }
    }
    var copied = 0;
    const batch = 16;
    for (var start = 0; start < files.length && !progress.cancelled; start += batch) {
      final chunk = files.sublist(start, (start + batch).clamp(0, files.length));
      final toScan = <String>[];
      for (final f in chunk) {
        try {
          final needsCopy = copy && !p.isWithin(paths.musicDir.path, f) && !_known(f, copy);
          if (needsCopy && budget != null) {
            final size = File(f).lengthSync();
            if (copied + size > budget) {
              progress.failures.add('${p.basename(f)} : limite d\'espace atteinte');
              progress.done++;
              continue;
            }
            copied += size;
          }
          final target = copy && !p.isWithin(paths.musicDir.path, f) ? copyIntoLibrary(f, paths.musicDir.path) : f;
          if (db.hasPath(paths.encode(target))) {
            progress.skipped++;
            progress.done++;
          } else {
            toScan.add(target);
          }
        } catch (e) {
          progress.failures.add('${p.basename(f)} : $e');
          progress.done++;
        }
      }
      final scanned = await scanFiles(toScan, paths.artworkDir.path);
      for (final s in scanned) {
        db.insertTrack(
          path: paths.encode(s.path),
          title: s.title,
          artist: s.artist,
          album: s.album,
          albumArtist: s.albumArtist,
          genre: s.genre,
          year: s.year,
          trackNumber: s.trackNumber,
          discNumber: s.discNumber,
          durationMs: s.durationMs,
          artwork: s.artwork,
          fileSize: s.fileSize,
          format: s.format,
          bitrate: s.bitrate,
          sampleRate: s.sampleRate,
          lyrics: s.lyrics,
          ownedCopy: p.isWithin(paths.musicDir.path, s.path),
        );
        progress.added++;
        progress.done++;
      }
      notifyListeners();
    }
    progress.finished = true;
    if (progress.added > 0) {
      reload();
      progress.linkedFinds = autoLinkFinds();
      if (settings.autoGroupDuplicates) {
        for (final g in duplicates().where((g) => g.confidence >= 0.9)) {
          groupDuplicates(g);
        }
      }
    }
    notifyListeners();
    return progress;
  }

  void dismissImport() {
    importProgress = null;
    notifyListeners();
  }

  /// Rescanne les dossiers suivis (Windows) et le dossier Documents (iOS :
  /// fichiers déposés via l'app Fichiers ou le Finder).
  Future<ImportProgress?> rescan() async {
    final folders = [...db.watchedFolders(), paths.musicDir.path];
    if (Platform.isIOS) folders.add(paths.documents.path);
    final known = _byId.values.map((t) => paths.resolve(t.path)).toSet();
    final fresh = <String>{};
    for (final f in folders) {
      for (final file in listMediaFiles(f)) {
        if (!known.contains(file)) fresh.add(file);
      }
    }
    if (fresh.isEmpty) return null;
    // Les fichiers déjà dans un dossier suivi ne sont pas recopiés.
    return importPaths(fresh.toList(), mode: ImportMode.reference);
  }

  List<String> get watchedFolders => db.watchedFolders();

  Future<void> addWatchedFolder(String path) async {
    db.addWatchedFolder(path);
    notifyListeners();
    await importPaths([path], mode: ImportMode.reference);
  }

  void removeWatchedFolder(String path) {
    db.removeWatchedFolder(path);
    notifyListeners();
  }

  bool fileExists(Track t) => !isCloud(t) && File(paths.resolve(t.path)).existsSync();

  List<Track> missingFiles() => _byId.values.where((t) => !isCloud(t) && !fileExists(t)).toList();

  // ------------------------------------------------------------ Sons en ligne

  static const cloudPrefix = 'cloud:';

  /// Vrai si le titre s'écoute en ligne (pas encore téléchargé).
  bool isCloud(Track t) => t.path.startsWith(cloudPrefix);

  CloudSource? cloudOf(int trackId) => _cloud[trackId];

  /// Page du son sur TikTok (qu'il soit téléchargé ou non).
  String? soundPageOf(int trackId) {
    final c = _cloud[trackId];
    if (c == null) return null;
    if (c.pageUrl != null) return c.pageUrl;
    return c.platform == 'tiktok' ? 'https://www.tiktok.com/music/son-${c.remoteId}' : null;
  }

  /// Vidéo (ou lien) d'où vient ce titre : la dernière partagée, lue ou trouvée.
  String? originOf(int trackId) => db.linksOf(trackId).where((u) => !Uri.parse(u).pathSegments.contains('music')).firstOrNull;

  /// Ce que le lecteur ouvre : fichier local ; pour un son en ligne, sa copie
  /// en cache (vérifiée) si elle existe, sinon son lien audio.
  String playable(Track t) => isCloud(t) ? (cachedCloudFile(t)?.path ?? _cloud[t.id]?.url ?? '') : paths.resolve(t.path);

  /// Cache des sons en ligne écoutés (fichiers audio vérifiés).
  Directory get cloudCacheDir => Directory(p.join(paths.support.path, 'cloud-cache'));

  static const _cacheExts = ['.mp3', '.m4a', '.mp4', '.ogg', '.webm', '.flac', '.wav'];

  /// Nom de base (sans extension) du fichier en cache d'un son en ligne.
  String? cloudCacheBase(Track t) {
    final c = _cloud[t.id];
    return c == null ? null : p.join(cloudCacheDir.path, '${c.platform}-${c.remoteId}');
  }

  File? cachedCloudFile(Track t) {
    final base = cloudCacheBase(t);
    if (base == null) return null;
    for (final ext in _cacheExts) {
      final f = File('$base$ext');
      if (f.existsSync() && f.lengthSync() > 1024) return f;
    }
    return null;
  }

  /// Garde le cache sous [maxBytes] (les sons écoutés le moins récemment partent).
  /// Les morceaux de téléchargement récents (en cours) sont laissés.
  void trimCloudCache({int maxBytes = 400 * 1024 * 1024}) {
    final d = cloudCacheDir;
    if (!d.existsSync()) return;
    final stats = {for (final f in d.listSync().whereType<File>()) f: f.statSync()};
    final files = stats.keys.toList()..sort((a, b) => stats[b]!.accessed.compareTo(stats[a]!.accessed));
    final stale = DateTime.now().subtract(const Duration(hours: 1));
    var total = 0;
    for (final f in files) {
      final st = stats[f]!;
      final partial = f.path.endsWith('.download') || f.path.endsWith('.part');
      if (partial && st.modified.isAfter(stale)) continue;
      total += st.size;
      if (total > maxBytes || partial) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Sons en ligne d'un compte, dans l'ordre des favoris.
  List<Track> cloudTracksOf(int accountId) {
    final src = _cloud.values.where((c) => c.accountId == accountId).toList()..sort((a, b) => a.position.compareTo(b.position));
    return [for (final c in src) ?_byId[c.trackId]];
  }

  /// Ajoute ou met à jour des sons en ligne (favoris TikTok), avec leur image.
  /// Retourne les identifiants des titres, dans l'ordre.
  Future<List<int>> addCloudSounds(List<TikTokSound> sounds, {int? accountId, Future<List<int>?> Function(String url)? fetchBytes}) async {
    final ids = <int>[];
    // 1. Tous les sons d'un coup (une transaction : des milliers en quelques secondes).
    final now = DateTime.now();
    db.raw.execute('BEGIN');
    try {
      for (final (i, s) in sounds.indexed) {
        var id = db.cloudTrackId('tiktok', s.id);
        id ??= db.insertTrack(
          path: '${cloudPrefix}tiktok:${s.id}',
          title: s.title,
          artist: s.author,
          album: s.album.isNotEmpty ? s.album : 'TikTok',
          genre: 'TikTok',
          durationMs: s.duration.inMilliseconds,
          format: 'en ligne',
          addedAt: now.subtract(Duration(seconds: i)),
        );
        db.upsertCloud(id, platform: 'tiktok', remoteId: s.id, url: s.playUrl, pageUrl: s.pageUrl, accountId: accountId, position: i);
        ids.add(id);
      }
      db.raw.execute('COMMIT');
    } catch (_) {
      db.raw.execute('ROLLBACK');
      rethrow;
    }
    // 2. Images (seulement pour les sons qui en ont une et n'en avaient pas).
    if (fetchBytes != null) {
      for (final (i, s) in sounds.indexed) {
        if (s.cover == null) continue;
        final id = ids[i];
        if (db.trackById(id)?.artwork != null) continue;
        try {
          final bytes = await fetchBytes(s.cover!);
          if (bytes != null && bytes.isNotEmpty) {
            final name = '${sha1.convert(bytes)}.jpg';
            final out = File(p.join(paths.artworkDir.path, name));
            if (!out.existsSync()) out.writeAsBytesSync(bytes);
            db.setTrackArtwork(id, name);
          }
        } catch (e) {
          debugPrint('Image du son ${s.id} : $e');
        }
      }
    }
    reload();
    return ids;
  }

  /// Son en ligne encore incomplet (venu d'un export : ni nom, ni image, ni audio).
  bool needsDetails(Track t) {
    if (!isCloud(t)) return false;
    final c = _cloud[t.id];
    return t.artwork == null || t.artist == 'TikTok' || c?.url == null || c!.url!.isEmpty;
  }

  /// Complète un son en ligne relu sur sa page : lien audio, et nom, auteur,
  /// image et durée s'ils manquaient (sons venus d'un export).
  Future<void> completeCloudSound(int id, TikTokSound s, {Future<List<int>?> Function(String url)? fetchBytes}) async {
    final c = _cloud[id];
    final t = db.trackById(id);
    if (c == null || t == null) return;
    db.upsertCloud(id, platform: c.platform, remoteId: c.remoteId, url: s.playUrl, pageUrl: c.pageUrl, accountId: c.accountId, position: c.position);
    final placeholder = t.artist.isEmpty || t.artist == 'TikTok';
    if (placeholder && s.title.isNotEmpty) {
      db.updateTrackInfo(id, title: s.title, artist: s.author, album: s.album.isNotEmpty ? s.album : 'TikTok', genre: 'TikTok');
    }
    if (t.durationMs == 0 && s.duration > Duration.zero) {
      db.raw.execute('UPDATE tracks SET duration_ms = ? WHERE id = ?', [s.duration.inMilliseconds, id]);
    }
    if (t.artwork == null && s.cover != null && fetchBytes != null) {
      try {
        final bytes = await fetchBytes(s.cover!);
        if (bytes != null && bytes.isNotEmpty) {
          final name = '${sha1.convert(bytes)}.jpg';
          final out = File(p.join(paths.artworkDir.path, name));
          if (!out.existsSync()) out.writeAsBytesSync(bytes);
          db.setTrackArtwork(id, name);
        }
      } catch (_) {}
    }
    // Mise à jour ciblée (pas de rechargement des milliers d'autres sons).
    final fresh = db.trackById(id);
    _cloud[id] = CloudSource(trackId: id, platform: c.platform, remoteId: c.remoteId, url: s.playUrl ?? c.url, pageUrl: c.pageUrl, accountId: c.accountId, position: c.position);
    if (fresh != null) _replace(fresh);
  }

  /// Retire les sons en ligne (non téléchargés) qui ne sont plus en favori.
  void pruneCloud(int accountId, Set<int> keep) {
    for (final c in _cloud.values.where((c) => c.accountId == accountId && !keep.contains(c.trackId))) {
      final t = _byId[c.trackId];
      if (t != null && isCloud(t)) db.deleteTrack(t.id);
    }
    reload();
  }

  /// Playlist automatique (ex. « Favoris TikTok · @nom »), créée ou mise à jour.
  int syncPlaylist(String name, List<int> trackIds) {
    final existing = _playlists.where((pl) => pl.name == name).firstOrNull;
    final id = existing?.id ?? db.createPlaylist(name, trackIds: trackIds);
    if (existing != null) db.setPlaylistTracks(id, trackIds);
    _refreshPlaylists();
    return id;
  }

  /// Ajoute [ids] en tête de la playlist [name] (créée si besoin), sans doublon.
  int prependToPlaylist(String name, List<int> ids) {
    final existing = _playlists.where((pl) => pl.name == name).firstOrNull;
    return syncPlaylist(name, [...ids, ...?existing?.trackIds.where((id) => !ids.contains(id))]);
  }

  /// Le son a été téléchargé : même titre (playlists, favoris gardés), fichier local.
  void attachDownloadedFile(Track t, String path) {
    final f = File(path);
    db.setTrackFile(t.id, path: paths.encode(path), fileSize: f.lengthSync(), format: p.extension(path).replaceFirst('.', '').toLowerCase());
    _refreshTrack(t.id);
  }

  /// Relit un seul titre (sans recharger les milliers d'autres) ; l'affichage
  /// est prévenu une fois pour une rafale de changements (téléchargements).
  void _refreshTrack(int id) {
    final fresh = db.trackById(id);
    if (fresh == null) return reload();
    _replace(fresh, soon: true);
  }

  Timer? _notifySoon;

  @override
  void dispose() {
    _notifySoon?.cancel();
    super.dispose();
  }

  /// Retire de la bibliothèque. Les copies gérées par FLŌ sont supprimées
  /// seulement si [deleteOwnedCopy] ; les fichiers référencés ne le sont jamais.
  void remove(Iterable<Track> tracks, {bool deleteOwnedCopy = false}) {
    for (final t in tracks) {
      db.deleteTrack(t.id);
      if (deleteOwnedCopy && t.ownedCopy) {
        final f = File(paths.resolve(t.path));
        if (f.existsSync()) f.deleteSync();
      }
    }
    reload();
  }

  /// Supprime vraiment les fichiers de l'appareil (et de la bibliothèque).
  /// Retourne les fichiers qui n'ont pas pu être supprimés.
  List<String> deleteFiles(Iterable<Track> tracks) {
    final failures = <String>[];
    for (final t in tracks) {
      final f = File(paths.resolve(t.path));
      try {
        if (f.existsSync()) f.deleteSync();
        final lrc = File(p.setExtension(f.path, '.lrc'));
        if (lrc.existsSync()) lrc.deleteSync();
        db.deleteTrack(t.id);
      } on FileSystemException catch (e) {
        failures.add('${t.title} : ${e.osError?.message ?? e.message}');
      }
    }
    reload();
    return failures;
  }

  /// Corrige la durée quand les tags ne la donnaient pas.
  void updateDuration(int id, Duration d) {
    final t = _byId[id];
    if (t == null || t.durationMs > 0 || d <= Duration.zero) return;
    db.raw.execute('UPDATE tracks SET duration_ms = ? WHERE id = ?', [d.inMilliseconds, id]);
    _byId[id] = Track(
      id: t.id, path: t.path, title: t.title, artist: t.artist, album: t.album, albumArtist: t.albumArtist,
      genre: t.genre, year: t.year, trackNumber: t.trackNumber, discNumber: t.discNumber, durationMs: d.inMilliseconds,
      artwork: t.artwork, addedAt: t.addedAt, favorite: t.favorite, playCount: t.playCount, lastPlayedAt: t.lastPlayedAt,
      fileSize: t.fileSize, format: t.format, bitrate: t.bitrate, sampleRate: t.sampleRate, lyrics: t.lyrics,
      variantOf: t.variantOf, excludedFromRemix: t.excludedFromRemix, ownedCopy: t.ownedCopy,
    );
    // Même titre, même place : pas de nouveau tri des milliers de sons.
    final i = _visible.indexWhere((x) => x.id == id);
    if (i >= 0) _visible[i] = _byId[id]!;
  }

  // ------------------------------------------------------------ Modifications

  void toggleFavorite(Track t) {
    db.setFavorite(t.id, !t.favorite);
    _replace(t.copyWith(favorite: !t.favorite));
  }

  void setExcludedFromRemix(Track t, bool v) {
    db.setExcludedFromRemix(t.id, v);
    _replace(t.copyWith(excludedFromRemix: v));
  }

  /// Les métadonnées éditées manuellement priment sur les suggestions.
  void editInfo(Track t, {required String title, required String artist, required String album, required String genre}) {
    db.updateTrackInfo(t.id, title: title, artist: artist, album: album, genre: genre);
    reload();
  }

  void recordPlay(Track t, Duration listened) {
    db.recordPlay(t.id, listened, keepHistory: settings.keepHistory);
    _replace(t.copyWith(playCount: t.playCount + 1, lastPlayedAt: DateTime.now()));
  }

  /// Remplace un titre déjà chargé. [soon] : l'affichage est prévenu une
  /// seule fois pour une rafale de changements (téléchargements en série).
  void _replace(Track t, {bool soon = false}) {
    _byId[t.id] = t;
    final i = _visible.indexWhere((x) => x.id == t.id);
    if (i >= 0) _visible[i] = t;
    _albums = null;
    _artists = null;
    if (!soon) return notifyListeners();
    _notifySoon ??= Timer(const Duration(milliseconds: 250), () {
      _notifySoon = null;
      notifyListeners();
    });
  }

  // -------------------------------------------------------------- Playlists

  int createPlaylist(String name, [List<int> ids = const []]) {
    final id = db.createPlaylist(name, trackIds: ids);
    _refreshPlaylists();
    return id;
  }

  Playlist? playlist(int id) => _playlists.where((p) => p.id == id).firstOrNull;

  void renamePlaylist(int id, String name) {
    db.renamePlaylist(id, name);
    _refreshPlaylists();
  }

  void addToPlaylist(int id, List<int> trackIds) {
    final pl = playlist(id);
    if (pl == null) return;
    db.setPlaylistTracks(id, [...pl.trackIds, ...trackIds]);
    _refreshPlaylists();
  }

  void setPlaylistTracks(int id, List<int> trackIds) {
    db.setPlaylistTracks(id, trackIds);
    _refreshPlaylists();
  }

  void trashPlaylist(int id) {
    db.trashPlaylist(id);
    _refreshPlaylists();
  }

  void restorePlaylist(int id) {
    db.restorePlaylist(id);
    _refreshPlaylists();
  }

  void deletePlaylistForever(int id) {
    db.deletePlaylistForever(id);
    _refreshPlaylists();
  }

  /// Exclut (ou réintègre) tout un album des fondus AutoRemix.
  void setAlbumExcludedFromRemix(Album album, bool excluded) {
    for (final t in album.tracks) {
      db.setExcludedFromRemix(t.id, excluded);
    }
    reload();
  }

  // ------------------------------------------------------- Playlists M3U

  /// Exporte une playlist au format M3U étendu (lisible par VLC, foobar2000…).
  String exportM3u(int playlistId) {
    final pl = playlist(playlistId);
    final b = StringBuffer('#EXTM3U\n#PLAYLIST:${pl?.name ?? 'FLŌ'}\n');
    for (final t in resolve(pl?.trackIds ?? const [])) {
      final who = t.displayArtist.isEmpty ? t.title : '${t.displayArtist} - ${t.title}';
      b.write('#EXTINF:${t.durationMs ~/ 1000},$who\n${paths.resolve(t.path)}\n');
    }
    return b.toString();
  }

  /// Importe une playlist M3U/M3U8 : les fichiers déjà connus sont reliés,
  /// les autres sont importés s'ils existent. Retourne (id, trouvés, manquants).
  Future<(int, int, int)> importM3u(String content, {required String baseDir, required String name}) async {
    final ids = <int>[];
    var missing = 0;
    var title = name;
    final byPath = {for (final t in _byId.values) paths.resolve(t.path): t.id};
    final toImport = <String>[];
    final order = <String>[];
    for (final raw in const LineSplitter().convert(content)) {
      final line = raw.trim().replaceFirst('\uFEFF', '');
      if (line.startsWith('#PLAYLIST:')) title = line.substring(10).trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      var path = line.startsWith('file://') ? Uri.parse(line).toFilePath() : line;
      if (!p.isAbsolute(path)) path = p.normalize(p.join(baseDir, path.replaceAll('\\', p.separator)));
      order.add(path);
      if (!byPath.containsKey(path)) {
        if (File(path).existsSync() && isSupportedMedia(path)) {
          toImport.add(path);
        } else {
          missing++;
        }
      }
    }
    if (toImport.isNotEmpty) await importPaths(toImport, mode: ImportMode.reference);
    final fresh = {for (final t in _byId.values) paths.resolve(t.path): t.id};
    for (final path in order) {
      final id = fresh[path];
      if (id != null) ids.add(id);
    }
    final id = createPlaylist(title.isEmpty ? name : title, ids);
    return (id, ids.length, missing);
  }

  // -------------------------------------------------------------- Doublons

  List<DuplicateGroup> duplicates() => Duplicates.find(_visible);

  /// Regroupement non destructif : les autres versions pointent vers la référence.
  /// Favoris, historique et playlists sont conservés.
  void groupDuplicates(DuplicateGroup g, {Track? preferred}) {
    final ref = preferred ?? g.preferred;
    for (final t in g.tracks) {
      if (t.id == ref.id) continue;
      db.setVariantOf(t.id, ref.id);
      if (t.favorite && !ref.favorite) db.setFavorite(ref.id, true);
    }
    reload();
  }

  void ungroup(Track variant) {
    db.setVariantOf(variant.id, null);
    reload();
  }

  /// Change la version de référence d'un groupe.
  void makePreferred(Track variant) {
    final oldRef = variant.variantOf;
    if (oldRef == null) return;
    for (final t in variantsOf(oldRef)) {
      db.setVariantOf(t.id, t.id == variant.id ? null : variant.id);
    }
    db.setVariantOf(oldRef, variant.id);
    reload();
  }

  // -------------------------------------------------------------- Recherche

  List<Track> search(String q) {
    final hits = db.searchTrackIds(q);
    final out = <Track>[];
    final seen = <int>{};
    for (final id in hits) {
      var t = _byId[id];
      if (t == null) continue;
      if (t.variantOf != null) t = _byId[t.variantOf!] ?? t;
      if (seen.add(t.id)) out.add(t);
    }
    return out;
  }

  List<String> get recentSearches => settings.keepSearchHistory ? db.recentSearches() : const [];
  void addSearch(String q) {
    if (settings.keepSearchHistory && q.trim().length > 1) db.addSearch(q.trim());
  }

  void clearSearches() {
    db.clearSearches();
    notifyListeners();
  }

  ListeningStats stats() => db.stats(_byId);

  void clearHistory() {
    db.clearHistory();
    reload();
  }

  // ------------------------------------------------------- Sauvegarde locale

  /// Export portable : métadonnées, favoris, compteurs, playlists, réglages.
  /// Les fichiers audio ne sont pas inclus.
  String exportJson() {
    final data = {
      'app': 'FLŌ',
      'format': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'tracks': [
        for (final t in _byId.values)
          {
            'id': t.id,
            'path': t.path,
            'title': t.title,
            'artist': t.artist,
            'album': t.album,
            'genre': t.genre,
            'durationMs': t.durationMs,
            'favorite': t.favorite,
            'playCount': t.playCount,
            'variantOf': t.variantOf,
            'excludedFromRemix': t.excludedFromRemix,
            'addedAt': t.addedAt.millisecondsSinceEpoch,
          }
      ],
      'playlists': [
        for (final pl in db.playlists()) {'name': pl.name, 'tracks': pl.trackIds}
      ],
      'smartPlaylists': [
        for (final sp in db.smartPlaylists()) {'name': sp.name, 'rules': sp.rules.toJson()}
      ],
      'settings': settings.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Restaure une sauvegarde : les titres sont rapprochés par chemin, puis par
  /// titre + artiste + durée. Retourne le nombre de titres retrouvés.
  Future<int> importJson(String json) async {
    final data = jsonDecode(json) as Map<String, dynamic>;
    if (data['app'] != 'FLŌ') throw const FormatException('Fichier de sauvegarde FLŌ invalide');
    final idMap = <int, int>{};
    final byPath = {for (final t in _byId.values) t.path: t};
    for (final raw in (data['tracks'] as List).cast<Map<String, dynamic>>()) {
      Track? match = byPath[raw['path']];
      match ??= _byId.values.where((t) =>
          t.title.toLowerCase() == (raw['title'] as String).toLowerCase() &&
          t.artist.toLowerCase() == (raw['artist'] as String).toLowerCase() &&
          ((t.durationMs - (raw['durationMs'] as int)).abs() < 3000)).firstOrNull;
      if (match == null) continue;
      idMap[raw['id'] as int] = match.id;
      if (raw['favorite'] == true) db.setFavorite(match.id, true);
      if (raw['excludedFromRemix'] == true) db.setExcludedFromRemix(match.id, true);
      final pc = raw['playCount'] as int? ?? 0;
      if (pc > match.playCount) db.raw.execute('UPDATE tracks SET play_count = ? WHERE id = ?', [pc, match.id]);
    }
    for (final raw in (data['tracks'] as List).cast<Map<String, dynamic>>()) {
      final v = raw['variantOf'] as int?;
      final me = idMap[raw['id'] as int];
      if (v != null && me != null && idMap[v] != null) db.setVariantOf(me, idMap[v]);
    }
    final existing = db.playlists().map((p) => p.name).toSet();
    for (final pl in (data['playlists'] as List).cast<Map<String, dynamic>>()) {
      final ids = [for (final id in (pl['tracks'] as List).cast<int>()) ?idMap[id]];
      var name = pl['name'] as String;
      if (existing.contains(name)) name = '$name (restaurée)';
      db.createPlaylist(name, trackIds: ids);
    }
    final existingSmart = db.smartPlaylists().map((p) => p.name).toSet();
    for (final sp in ((data['smartPlaylists'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      final name = sp['name'] as String;
      if (existingSmart.contains(name)) continue;
      db.createSmartPlaylist(name, SmartRules.fromJson(sp['rules'] as Map<String, dynamic>));
    }
    if (data['settings'] is Map<String, dynamic>) await settings.restoreJson(data['settings'] as Map<String, dynamic>);
    reload();
    return idMap.length;
  }

  /// Espace utilisé par les copies FLŌ et le cache de pochettes.
  (int, int) storageUsage() {
    int size(Directory d) {
      if (!d.existsSync()) return 0;
      var s = 0;
      for (final e in d.listSync(recursive: true)) {
        if (e is File) s += e.lengthSync();
      }
      return s;
    }

    return (size(paths.musicDir), size(paths.artworkDir));
  }

  /// Supprime les pochettes qui ne sont plus utilisées.
  int cleanArtworkCache() {
    final used = _byId.values.map((t) => t.artwork).whereType<String>().toSet();
    var removed = 0;
    for (final e in paths.artworkDir.listSync()) {
      if (e is File && !used.contains(p.basename(e.path))) {
        e.deleteSync();
        removed++;
      }
    }
    notifyListeners();
    return removed;
  }
}
