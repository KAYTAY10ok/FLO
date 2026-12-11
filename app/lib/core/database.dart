import 'dart:io';
import 'package:sqlite3/sqlite3.dart';

import 'models.dart';
import 'smart_import.dart';
import 'smart_rules.dart';

/// Catalogue local SQLite de FLŌ.
///
/// Accès synchrone (sqlite3 natif) : les requêtes sont rapides et indexées ;
/// les opérations lourdes (lecture des tags) se font hors de ce fichier, en isolate.
class FloDatabase {
  FloDatabase._(this._db) {
    _migrate();
  }

  factory FloDatabase.open(String path) => FloDatabase._(sqlite3.open(path));
  factory FloDatabase.inMemory() => FloDatabase._(sqlite3.openInMemory());

  final Database _db;
  static const schemaVersion = 7;

  void dispose() => _db.close();

  /// Copie complète et cohérente de la base dans [path] (sauvegarde), même
  /// pendant qu'elle est utilisée.
  void snapshotTo(String path) {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
    _db.execute('VACUUM INTO ?', [path]);
  }

  void _migrate() {
    _db.execute('PRAGMA foreign_keys = ON;');
    _db.execute('PRAGMA journal_mode = WAL;');
    final v = _db.select('PRAGMA user_version').first.values.first as int;
    if (v < 1) {
      _db.execute('''
        CREATE TABLE tracks (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          path TEXT NOT NULL UNIQUE,
          title TEXT NOT NULL,
          artist TEXT NOT NULL DEFAULT '',
          album TEXT NOT NULL DEFAULT '',
          album_artist TEXT NOT NULL DEFAULT '',
          genre TEXT NOT NULL DEFAULT '',
          year INTEGER,
          track_number INTEGER,
          disc_number INTEGER,
          duration_ms INTEGER NOT NULL DEFAULT 0,
          artwork TEXT,
          added_at INTEGER NOT NULL,
          favorite INTEGER NOT NULL DEFAULT 0,
          play_count INTEGER NOT NULL DEFAULT 0,
          last_played_at INTEGER,
          file_size INTEGER NOT NULL DEFAULT 0,
          format TEXT NOT NULL DEFAULT '',
          bitrate INTEGER,
          sample_rate INTEGER,
          lyrics TEXT,
          variant_of INTEGER REFERENCES tracks(id) ON DELETE SET NULL,
          excluded_from_remix INTEGER NOT NULL DEFAULT 0,
          owned_copy INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX idx_tracks_album ON tracks(album_artist, album);
        CREATE INDEX idx_tracks_artist ON tracks(artist);
        CREATE INDEX idx_tracks_added ON tracks(added_at);

        CREATE VIRTUAL TABLE tracks_fts USING fts5(
          title, artist, album, album_artist, genre,
          content='tracks', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
        );
        CREATE TRIGGER tracks_ai AFTER INSERT ON tracks BEGIN
          INSERT INTO tracks_fts(rowid, title, artist, album, album_artist, genre)
          VALUES (new.id, new.title, new.artist, new.album, new.album_artist, new.genre);
        END;
        CREATE TRIGGER tracks_ad AFTER DELETE ON tracks BEGIN
          INSERT INTO tracks_fts(tracks_fts, rowid, title, artist, album, album_artist, genre)
          VALUES ('delete', old.id, old.title, old.artist, old.album, old.album_artist, old.genre);
        END;
        CREATE TRIGGER tracks_au AFTER UPDATE OF title, artist, album, album_artist, genre ON tracks BEGIN
          INSERT INTO tracks_fts(tracks_fts, rowid, title, artist, album, album_artist, genre)
          VALUES ('delete', old.id, old.title, old.artist, old.album, old.album_artist, old.genre);
          INSERT INTO tracks_fts(rowid, title, artist, album, album_artist, genre)
          VALUES (new.id, new.title, new.artist, new.album, new.album_artist, new.genre);
        END;

        CREATE TABLE playlists (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted_at INTEGER
        );
        CREATE TABLE playlist_items (
          playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
          position INTEGER NOT NULL,
          track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
          PRIMARY KEY (playlist_id, position)
        );

        CREATE TABLE play_history (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
          played_at INTEGER NOT NULL,
          listened_ms INTEGER NOT NULL
        );
        CREATE INDEX idx_history_time ON play_history(played_at);

        CREATE TABLE search_history (
          query TEXT PRIMARY KEY,
          searched_at INTEGER NOT NULL
        );

        CREATE TABLE watched_folders (
          path TEXT PRIMARY KEY
        );

        PRAGMA user_version = 1;
      ''');
    }
    if (v < 2) {
      _db.execute('''
        CREATE TABLE smart_playlists (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          rules TEXT NOT NULL,
          created_at INTEGER NOT NULL
        );
        PRAGMA user_version = 2;
      ''');
    }
    if (v < 3) {
      _db.execute('''
        CREATE TABLE finds (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          url TEXT NOT NULL UNIQUE,
          kind TEXT NOT NULL,
          title TEXT,
          saved_at INTEGER,
          added_at INTEGER NOT NULL,
          track_id INTEGER REFERENCES tracks(id) ON DELETE SET NULL
        );
        PRAGMA user_version = 3;
      ''');
    }
    if (v < 4) {
      _db.execute('''
        CREATE TABLE track_analysis (
          track_id INTEGER PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
          data TEXT,
          analyzed_at INTEGER NOT NULL
        );
        ALTER TABLE finds ADD COLUMN external TEXT;
        ALTER TABLE finds ADD COLUMN caption TEXT;
        ALTER TABLE finds ADD COLUMN author TEXT;
        PRAGMA user_version = 4;
      ''');
    }
    if (v < 5) {
      _db.execute('''
        CREATE TABLE accounts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          platform TEXT NOT NULL,
          name TEXT NOT NULL,
          avatar TEXT,
          auth TEXT,
          synced_at INTEGER,
          created_at INTEGER NOT NULL
        );
        ALTER TABLE finds ADD COLUMN thumbnail TEXT;
        ALTER TABLE finds ADD COLUMN account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL;
        ALTER TABLE finds ADD COLUMN download TEXT;
        PRAGMA user_version = 5;
      ''');
    }
    if (v < 6) {
      // Sons en ligne (favoris TikTok) : écoutés depuis le cloud ou téléchargés.
      _db.execute('''
        CREATE TABLE cloud_tracks (
          track_id INTEGER PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
          platform TEXT NOT NULL,
          remote_id TEXT NOT NULL,
          url TEXT,
          page_url TEXT,
          account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
          position INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL
        );
        CREATE UNIQUE INDEX cloud_remote ON cloud_tracks(platform, remote_id);
        PRAGMA user_version = 6;
      ''');
    }
    if (v < 7) {
      // Liens déjà lus (vidéo ou son partagé, lien court) → son obtenu :
      // un lien repartagé ou réimporté n'est plus relu sur TikTok.
      _db.execute('''
        CREATE TABLE links (
          url TEXT PRIMARY KEY,
          track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
          added_at INTEGER NOT NULL
        );
        CREATE INDEX links_track ON links(track_id);
        -- Sons à télécharger : la file survit à la fermeture de l'app.
        CREATE TABLE download_queue (
          track_id INTEGER PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
          seq INTEGER NOT NULL
        );
        PRAGMA user_version = 7;
      ''');
    }
  }

  // ---------------------------------------------------------------- Titres

  static Track _track(Row r) => Track(
        id: r['id'] as int,
        path: r['path'] as String,
        title: r['title'] as String,
        artist: r['artist'] as String,
        album: r['album'] as String,
        albumArtist: r['album_artist'] as String,
        genre: r['genre'] as String,
        year: r['year'] as int?,
        trackNumber: r['track_number'] as int?,
        discNumber: r['disc_number'] as int?,
        durationMs: r['duration_ms'] as int,
        artwork: r['artwork'] as String?,
        addedAt: DateTime.fromMillisecondsSinceEpoch(r['added_at'] as int),
        favorite: (r['favorite'] as int) == 1,
        playCount: r['play_count'] as int,
        lastPlayedAt: r['last_played_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['last_played_at'] as int),
        fileSize: r['file_size'] as int,
        format: r['format'] as String,
        bitrate: r['bitrate'] as int?,
        sampleRate: r['sample_rate'] as int?,
        lyrics: r['lyrics'] as String?,
        variantOf: r['variant_of'] as int?,
        excludedFromRemix: (r['excluded_from_remix'] as int) == 1,
        ownedCopy: (r['owned_copy'] as int) == 1,
      );

  List<Track> allTracks() => _db.select('SELECT * FROM tracks ORDER BY title COLLATE NOCASE').map(_track).toList();

  Track? trackById(int id) {
    final rs = _db.select('SELECT * FROM tracks WHERE id = ?', [id]);
    return rs.isEmpty ? null : _track(rs.first);
  }

  bool hasPath(String path) => _db.select('SELECT 1 FROM tracks WHERE path = ?', [path]).isNotEmpty;

  int insertTrack({
    required String path,
    required String title,
    String artist = '',
    String album = '',
    String albumArtist = '',
    String genre = '',
    int? year,
    int? trackNumber,
    int? discNumber,
    int durationMs = 0,
    String? artwork,
    int fileSize = 0,
    String format = '',
    int? bitrate,
    int? sampleRate,
    String? lyrics,
    bool ownedCopy = false,
    DateTime? addedAt,
  }) {
    _db.execute('''
      INSERT INTO tracks (path, title, artist, album, album_artist, genre, year, track_number, disc_number,
        duration_ms, artwork, added_at, file_size, format, bitrate, sample_rate, lyrics, owned_copy)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(path) DO NOTHING
    ''', [
      path, title, artist, album, albumArtist, genre, year, trackNumber, discNumber, durationMs, artwork,
      (addedAt ?? DateTime.now()).millisecondsSinceEpoch, fileSize, format, bitrate, sampleRate, lyrics, ownedCopy ? 1 : 0,
    ]);
    return _db.select('SELECT id FROM tracks WHERE path = ?', [path]).first['id'] as int;
  }

  void updateTrackInfo(int id, {required String title, required String artist, required String album, required String genre}) {
    _db.execute('UPDATE tracks SET title = ?, artist = ?, album = ?, genre = ? WHERE id = ?', [title, artist, album, genre, id]);
  }

  void setFavorite(int id, bool value) => _db.execute('UPDATE tracks SET favorite = ? WHERE id = ?', [value ? 1 : 0, id]);

  void setExcludedFromRemix(int id, bool value) =>
      _db.execute('UPDATE tracks SET excluded_from_remix = ? WHERE id = ?', [value ? 1 : 0, id]);

  void setVariantOf(int id, int? reference) => _db.execute('UPDATE tracks SET variant_of = ? WHERE id = ?', [reference, id]);

  void deleteTrack(int id) => _db.execute('DELETE FROM tracks WHERE id = ?', [id]);

  void recordPlay(int trackId, Duration listened, {required bool keepHistory}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute('UPDATE tracks SET play_count = play_count + 1, last_played_at = ? WHERE id = ?', [now, trackId]);
    if (keepHistory) {
      _db.execute('INSERT INTO play_history (track_id, played_at, listened_ms) VALUES (?, ?, ?)',
          [trackId, now, listened.inMilliseconds]);
    }
  }

  void clearHistory() {
    _db.execute('DELETE FROM play_history');
    _db.execute('UPDATE tracks SET last_played_at = NULL');
  }

  /// Recherche plein texte, préfixe sur chaque mot, sans accents.
  List<int> searchTrackIds(String query, {int limit = 200}) {
    final terms = query
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'["*^:()]'), ''))
        .where((w) => w.isNotEmpty)
        .map((w) => '"$w"*')
        .join(' ');
    if (terms.isEmpty) return const [];
    return _db
        .select('SELECT rowid FROM tracks_fts WHERE tracks_fts MATCH ? ORDER BY rank LIMIT ?', [terms, limit])
        .map((r) => r['rowid'] as int)
        .toList();
  }

  // ------------------------------------------------------- Historique recherche

  List<String> recentSearches({int limit = 10}) => _db
      .select('SELECT query FROM search_history ORDER BY searched_at DESC LIMIT ?', [limit])
      .map((r) => r['query'] as String)
      .toList();

  void addSearch(String q) => _db.execute(
      'INSERT INTO search_history (query, searched_at) VALUES (?, ?) ON CONFLICT(query) DO UPDATE SET searched_at = excluded.searched_at',
      [q, DateTime.now().millisecondsSinceEpoch]);

  void clearSearches() => _db.execute('DELETE FROM search_history');

  // ---------------------------------------------------------------- Playlists

  List<Playlist> playlists({bool trash = false}) {
    final rows = _db.select(
        'SELECT * FROM playlists WHERE deleted_at IS ${trash ? 'NOT ' : ''}NULL ORDER BY ${trash ? 'deleted_at DESC' : 'updated_at DESC'}');
    return rows.map((r) {
      final id = r['id'] as int;
      return Playlist(
        id: id,
        name: r['name'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
        deletedAt: r['deleted_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['deleted_at'] as int),
        trackIds: _db
            .select('SELECT track_id FROM playlist_items WHERE playlist_id = ? ORDER BY position', [id])
            .map((x) => x['track_id'] as int)
            .toList(),
      );
    }).toList();
  }

  int createPlaylist(String name, {List<int> trackIds = const []}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute('INSERT INTO playlists (name, created_at, updated_at) VALUES (?, ?, ?)', [name, now, now]);
    final id = _db.lastInsertRowId;
    if (trackIds.isNotEmpty) setPlaylistTracks(id, trackIds);
    return id;
  }

  void renamePlaylist(int id, String name) => _db.execute(
      'UPDATE playlists SET name = ?, updated_at = ? WHERE id = ?', [name, DateTime.now().millisecondsSinceEpoch, id]);

  void setPlaylistTracks(int id, List<int> trackIds) {
    _db.execute('BEGIN');
    try {
      _db.execute('DELETE FROM playlist_items WHERE playlist_id = ?', [id]);
      final stmt = _db.prepare('INSERT INTO playlist_items (playlist_id, position, track_id) VALUES (?, ?, ?)');
      for (var i = 0; i < trackIds.length; i++) {
        stmt.execute([id, i, trackIds[i]]);
      }
      stmt.close();
      _db.execute('UPDATE playlists SET updated_at = ? WHERE id = ?', [DateTime.now().millisecondsSinceEpoch, id]);
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void trashPlaylist(int id) =>
      _db.execute('UPDATE playlists SET deleted_at = ? WHERE id = ?', [DateTime.now().millisecondsSinceEpoch, id]);

  void restorePlaylist(int id) => _db.execute('UPDATE playlists SET deleted_at = NULL WHERE id = ?', [id]);

  void deletePlaylistForever(int id) => _db.execute('DELETE FROM playlists WHERE id = ?', [id]);

  /// Vide la corbeille des listes supprimées depuis plus de [age].
  void purgeTrash({Duration age = const Duration(days: 30)}) => _db.execute(
      'DELETE FROM playlists WHERE deleted_at IS NOT NULL AND deleted_at < ?',
      [DateTime.now().subtract(age).millisecondsSinceEpoch]);

  // ----------------------------------------------------- Listes intelligentes

  List<SmartPlaylist> smartPlaylists() => _db
      .select('SELECT id, name, rules FROM smart_playlists ORDER BY created_at')
      .map((r) => SmartPlaylist(id: r['id'] as int, name: r['name'] as String, rules: SmartRules.decode(r['rules'] as String)))
      .toList();

  int createSmartPlaylist(String name, SmartRules rules) {
    _db.execute('INSERT INTO smart_playlists (name, rules, created_at) VALUES (?, ?, ?)',
        [name, rules.encode(), DateTime.now().millisecondsSinceEpoch]);
    return _db.lastInsertRowId;
  }

  void updateSmartPlaylist(int id, String name, SmartRules rules) =>
      _db.execute('UPDATE smart_playlists SET name = ?, rules = ? WHERE id = ?', [name, rules.encode(), id]);

  void deleteSmartPlaylist(int id) => _db.execute('DELETE FROM smart_playlists WHERE id = ?', [id]);

  // ------------------------------------------------------------ Analyse audio

  /// Analyses enregistrées (data null = analyse impossible, ne pas réessayer).
  Map<int, String?> analyses() => {
        for (final r in _db.select('SELECT track_id, data FROM track_analysis')) r['track_id'] as int: r['data'] as String?,
      };

  void saveAnalysis(int trackId, String? json) => _db.execute(
      'INSERT INTO track_analysis (track_id, data, analyzed_at) VALUES (?, ?, ?) '
      'ON CONFLICT(track_id) DO UPDATE SET data = excluded.data, analyzed_at = excluded.analyzed_at',
      [trackId, json, DateTime.now().millisecondsSinceEpoch]);

  void clearAnalyses() => _db.execute('DELETE FROM track_analysis');

  // ------------------------------------------------------------ À trouver

  List<Find> finds() => _db
      .select('SELECT * FROM finds ORDER BY COALESCE(saved_at, added_at) DESC')
      .map((r) => Find(
            id: r['id'] as int,
            url: r['url'] as String,
            kind: FindKind.values.firstWhere((k) => k.name == r['kind'], orElse: () => FindKind.shared),
            title: r['title'] as String?,
            savedAt: r['saved_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['saved_at'] as int),
            addedAt: DateTime.fromMillisecondsSinceEpoch(r['added_at'] as int),
            trackId: r['track_id'] as int?,
            external: r['external'] as String?,
            caption: r['caption'] as String?,
            author: r['author'] as String?,
            thumbnail: r['thumbnail'] as String?,
            accountId: r['account_id'] as int?,
            download: r['download'] as String?,
          ))
      .toList();

  /// Ajoute des liens ; retourne le nombre de nouveaux (les doublons sont ignorés).
  int addFinds(Iterable<FindEntry> entries) {
    final before = _db.select('SELECT COUNT(*) AS c FROM finds').first['c'] as int;
    final now = DateTime.now().millisecondsSinceEpoch;
    final stmt = _db.prepare(
        'INSERT OR IGNORE INTO finds (url, kind, title, saved_at, added_at, thumbnail, author, account_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?)');
    for (final e in entries) {
      stmt.execute([e.url, e.kind.name, e.title, e.date?.millisecondsSinceEpoch, now, e.thumbnail, e.author, e.accountId]);
    }
    stmt.close();
    return (_db.select('SELECT COUNT(*) AS c FROM finds').first['c'] as int) - before;
  }

  void setFindPreview(int id, String? caption, String? author, {String? thumbnail}) => _db.execute(
      'UPDATE finds SET caption = ?, author = COALESCE(?, author), thumbnail = COALESCE(?, thumbnail) WHERE id = ?',
      [caption, author, thumbnail, id]);

  /// État de téléchargement : null, `queued`, `running`, `failed:raison`.
  void setFindDownload(int id, String? state) => _db.execute('UPDATE finds SET download = ? WHERE id = ?', [state, id]);

  // ---------------------------------------------------------- Sons en ligne

  /// Liens audio des sons en ligne : id du titre → (plateforme, id distant, lien, page, compte, position).
  Map<int, CloudSource> cloudSources() => {
        for (final r in _db.select('SELECT * FROM cloud_tracks'))
          r['track_id'] as int: CloudSource(
            trackId: r['track_id'] as int,
            platform: r['platform'] as String,
            remoteId: r['remote_id'] as String,
            url: r['url'] as String?,
            pageUrl: r['page_url'] as String?,
            accountId: r['account_id'] as int?,
            position: r['position'] as int,
          ),
      };

  /// Son déjà obtenu à partir de ce lien (null s'il n'a jamais été lu).
  int? linkedTrack(String url) {
    final rs = _db.select('SELECT track_id FROM links WHERE url = ?', [url]);
    return rs.isEmpty ? null : rs.first['track_id'] as int;
  }

  void rememberLink(String url, int trackId) => _db.execute(
      'INSERT OR REPLACE INTO links (url, track_id, added_at) VALUES (?, ?, ?)', [url, trackId, DateTime.now().millisecondsSinceEpoch]);

  /// Liens d'où vient ce son (partagés, lus ou trouvés), du plus récent au plus ancien.
  List<String> linksOf(int trackId) => [
        for (final r in _db.select('''
          SELECT url, added_at FROM links WHERE track_id = ?
          UNION SELECT url, added_at FROM finds WHERE track_id = ?
          ORDER BY added_at DESC''', [trackId, trackId]))
          r['url'] as String
      ];

  // ------------------------------------------------- File de téléchargement

  List<int> downloadQueue() => [for (final r in _db.select('SELECT track_id FROM download_queue ORDER BY seq')) r['track_id'] as int];

  void enqueueDownloads(List<int> ids) {
    if (ids.isEmpty) return;
    final start = (_db.select('SELECT COALESCE(MAX(seq), 0) AS m FROM download_queue').first['m'] as int) + 1;
    _db.execute('BEGIN');
    try {
      final stmt = _db.prepare('INSERT OR IGNORE INTO download_queue (track_id, seq) VALUES (?, ?)');
      for (final (i, id) in ids.indexed) {
        stmt.execute([id, start + i]);
      }
      stmt.close();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void dequeueDownload(int id) => _db.execute('DELETE FROM download_queue WHERE track_id = ?', [id]);
  void clearDownloadQueue() => _db.execute('DELETE FROM download_queue');

  int? cloudTrackId(String platform, String remoteId) {
    final rs = _db.select('SELECT track_id FROM cloud_tracks WHERE platform = ? AND remote_id = ?', [platform, remoteId]);
    return rs.isEmpty ? null : rs.first['track_id'] as int;
  }

  void upsertCloud(int trackId, {required String platform, required String remoteId, String? url, String? pageUrl, int? accountId, int position = 0}) =>
      _db.execute('''
        INSERT INTO cloud_tracks (track_id, platform, remote_id, url, page_url, account_id, position, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(track_id) DO UPDATE SET url = COALESCE(excluded.url, url), page_url = COALESCE(excluded.page_url, page_url),
          account_id = COALESCE(account_id, excluded.account_id), position = excluded.position, updated_at = excluded.updated_at
      ''', [trackId, platform, remoteId, url, pageUrl, accountId, position, DateTime.now().millisecondsSinceEpoch]);

  /// Le son a été téléchargé : le titre pointe désormais vers le fichier local.
  void setTrackFile(int id, {required String path, required int fileSize, required String format, bool ownedCopy = true}) => _db.execute(
      'UPDATE tracks SET path = ?, file_size = ?, format = ?, owned_copy = ? WHERE id = ?', [path, fileSize, format, ownedCopy ? 1 : 0, id]);

  void setTrackArtwork(int id, String artwork) => _db.execute('UPDATE tracks SET artwork = ? WHERE id = ?', [artwork, id]);

  // ---------------------------------------------------------------- Comptes

  List<Account> accounts() => _db
      .select('SELECT * FROM accounts ORDER BY created_at')
      .map((r) => Account(
            id: r['id'] as int,
            platform: SocialPlatform.values.firstWhere((p) => p.name == r['platform'], orElse: () => SocialPlatform.other),
            name: r['name'] as String,
            avatar: r['avatar'] as String?,
            auth: r['auth'] as String?,
            syncedAt: r['synced_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['synced_at'] as int),
          ))
      .toList();

  int createAccount(SocialPlatform platform, String name, {String? avatar, String? auth}) {
    _db.execute('INSERT INTO accounts (platform, name, avatar, auth, created_at) VALUES (?, ?, ?, ?, ?)',
        [platform.name, name, avatar, auth, DateTime.now().millisecondsSinceEpoch]);
    return _db.lastInsertRowId;
  }

  void updateAccount(int id, {String? name, String? avatar, String? auth, DateTime? syncedAt}) => _db.execute(
      'UPDATE accounts SET name = COALESCE(?, name), avatar = COALESCE(?, avatar), auth = COALESCE(?, auth), synced_at = COALESCE(?, synced_at) WHERE id = ?',
      [name, avatar, auth, syncedAt?.millisecondsSinceEpoch, id]);

  /// Supprime le compte et ses favoris encore « à trouver » (les titres déjà ajoutés restent).
  void deleteAccount(int id) {
    _db.execute('DELETE FROM finds WHERE account_id = ? AND track_id IS NULL AND external IS NULL', [id]);
    _db.execute('DELETE FROM accounts WHERE id = ?', [id]);
  }

  void setFindExternal(int id, String? external) => _db.execute('UPDATE finds SET external = ? WHERE id = ?', [external, id]);

  void linkFind(int id, int? trackId) => _db.execute('UPDATE finds SET track_id = ? WHERE id = ?', [trackId, id]);
  void renameFind(int id, String? title) => _db.execute('UPDATE finds SET title = ? WHERE id = ?', [title, id]);
  void deleteFind(int id) => _db.execute('DELETE FROM finds WHERE id = ?', [id]);

  // ------------------------------------------------------------ Dossiers suivis

  List<String> watchedFolders() => _db.select('SELECT path FROM watched_folders').map((r) => r['path'] as String).toList();
  void addWatchedFolder(String path) => _db.execute('INSERT OR IGNORE INTO watched_folders (path) VALUES (?)', [path]);
  void removeWatchedFolder(String path) => _db.execute('DELETE FROM watched_folders WHERE path = ?', [path]);

  // ---------------------------------------------------------------- Statistiques

  ListeningStats stats(Map<int, Track> tracks, {int days = 30}) {
    final since = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    final total = _db.select('SELECT COALESCE(SUM(listened_ms),0) AS s, COUNT(*) AS c FROM play_history WHERE played_at >= ?', [since]).first;
    final top = _db.select('''
      SELECT track_id, COUNT(*) AS c FROM play_history WHERE played_at >= ?
      GROUP BY track_id ORDER BY c DESC LIMIT 10''', [since]);
    final artistCounts = <String, int>{};
    for (final r in _db.select('SELECT track_id, COUNT(*) AS c FROM play_history WHERE played_at >= ? GROUP BY track_id', [since])) {
      final t = tracks[r['track_id'] as int];
      if (t == null || t.displayArtist.isEmpty) continue;
      artistCounts[t.displayArtist] = (artistCounts[t.displayArtist] ?? 0) + (r['c'] as int);
    }
    final topArtists = artistCounts.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 6));
    final byDay = List<int>.filled(7, 0);
    for (final r in _db.select('SELECT played_at, listened_ms FROM play_history WHERE played_at >= ?', [start.millisecondsSinceEpoch])) {
      final d = DateTime.fromMillisecondsSinceEpoch(r['played_at'] as int);
      final idx = DateTime(d.year, d.month, d.day).difference(start).inDays;
      if (idx >= 0 && idx < 7) byDay[idx] += (r['listened_ms'] as int) ~/ 60000;
    }
    return ListeningStats(
      totalListened: Duration(milliseconds: total['s'] as int),
      playCount: total['c'] as int,
      topTracks: [
        for (final r in top)
          if (tracks[r['track_id'] as int] != null) (tracks[r['track_id'] as int]!, r['c'] as int),
      ],
      topArtists: topArtists.take(10).toList(),
      byDay: byDay,
    );
  }

  // ------------------------------------------------------------------- Brut

  /// Accès direct pour la sauvegarde/restauration.
  Database get raw => _db;
}

/// Source en ligne d'un titre (son TikTok écouté depuis le cloud).
class CloudSource {
  const CloudSource({required this.trackId, required this.platform, required this.remoteId, this.url, this.pageUrl, this.accountId, this.position = 0});
  final int trackId;
  final String platform;
  final String remoteId;
  final String? url;
  final String? pageUrl;
  final int? accountId;
  final int position;
}
