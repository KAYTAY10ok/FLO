import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/accounts_service.dart';
import '../../core/library.dart';
import '../../core/models.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../link_actions.dart';
import '../import_actions.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/track_tile.dart';
import 'detail_screens.dart';
import 'downloads_screen.dart';
import 'duplicates_screen.dart';
import 'accounts_screen.dart';
import 'add_screen.dart';
import 'smart_editor.dart';
import 'smart_import_screen.dart';
import 'track_picker.dart';
import '../playlist_files.dart';
import '../theme.dart';

enum TrackSort { title, artist, added, duration, plays }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 5, vsync: this);
  TrackSort _sort = TrackSort.title;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(context.tr('Bibliothèque', 'Library'), style: Theme.of(context).textTheme.headlineMedium),
        ),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: context.tr('Ajouter de la musique', 'Add music'),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => pushPage(context, const AddScreen()),
          ),
          const _DownloadsButton(),
          // Actions moins fréquentes regroupées dans « … ».
          PopupMenuButton<String>(
            tooltip: context.tr('Plus', 'More'),
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (v) => switch (v) {
              'link' => addLinksFlow(context),
              'import' => pushPage(context, const SmartImportScreen()),
              'duplicates' => pushPage(context, const DuplicatesScreen()),
              _ => rescanLibrary(context),
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'link', child: ListTile(leading: const Icon(Icons.content_paste_rounded), title: Text(context.tr('Coller un lien', 'Paste a link')), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'import', child: ListTile(leading: const Icon(Icons.move_to_inbox_rounded), title: Text(context.tr('Liens et vidéos', 'Links and videos')), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'duplicates', child: ListTile(leading: const Icon(Icons.layers_rounded), title: Text(context.tr('Doublons', 'Duplicates')), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'rescan', child: ListTile(leading: const Icon(Icons.refresh_rounded), title: Text(context.tr('Réanalyser', 'Rescan')), contentPadding: EdgeInsets.zero)),
            ],
          ),
          const AccountButton(),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: context.tr('Titres', 'Tracks')),
            const Tab(text: 'Albums'),
            Tab(text: context.tr('Artistes', 'Artists')),
            const Tab(text: 'Playlists'),
            Tab(text: context.tr('Favoris', 'Favorites')),
          ],
        ),
      ),
      body: library.isEmpty
          ? EmptyState(
              icon: Icons.library_music_rounded,
              title: context.tr('Ta bibliothèque est vide', 'Your library is empty'),
              message: Platform.isIOS
                  ? context.tr('Importe des fichiers, ou dépose-les dans le dossier FLŌ de l\'app Fichiers.',
                      'Import files, or drop them into the FLŌ folder in the Files app.')
                  : Platform.isAndroid
                      ? context.tr('Importe la musique de ton téléphone, ou ajoute tes sons TikTok.', 'Import music from your phone, or add your TikTok sounds.')
                      : context.tr('Importe des fichiers, ajoute un dossier ou glisse-dépose ta musique ici.',
                      'Import files, add a folder or drag and drop your music here.'),
              action: context.tr('Ajouter de la musique', 'Add music'),
              onAction: () => pushPage(context, const AddScreen()),
            )
          : TabBarView(controller: _tabs, children: [
              _tracksTab(library),
              _albumsTab(library),
              _artistsTab(library),
              const PlaylistsTab(),
              _favoritesTab(library),
            ]),
    );
  }

  List<Track> _sorted(List<Track> list) {
    final l = list.toList();
    int cmpStr(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    switch (_sort) {
      case TrackSort.title:
        l.sort((a, b) => cmpStr(a.title, b.title));
      case TrackSort.artist:
        l.sort((a, b) {
          final c = cmpStr(a.displayArtist, b.displayArtist);
          return c != 0 ? c : cmpStr(a.title, b.title);
        });
      case TrackSort.added:
        l.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      case TrackSort.duration:
        l.sort((a, b) => a.durationMs.compareTo(b.durationMs));
      case TrackSort.plays:
        l.sort((a, b) => b.playCount.compareTo(a.playCount));
    }
    return l;
  }

  Widget _tracksTab(Library library) {
    final tracks = _sorted(library.tracks);
    final player = context.read<PlayerController>();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
        child: Row(children: [
          Flexible(
            child: FilledButton.tonalIcon(
              onPressed: () => player.playTracks(tracks, shuffle: true),
              icon: const Icon(Icons.shuffle_rounded),
              label: Text(context.tr('Aléatoire', 'Shuffle'), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          // Le compteur prend la place restante et se cale à droite (près du tri).
          Expanded(
            child: Text(
              context.tr('${tracks.length} titres', '${tracks.length} tracks'),
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          PopupMenuButton<TrackSort>(
            tooltip: context.tr('Trier', 'Sort'),
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sort,
            onSelected: (s) => setState(() => _sort = s),
            itemBuilder: (_) => [
              PopupMenuItem(value: TrackSort.title, child: Text(context.tr('Titre', 'Title'))),
              PopupMenuItem(value: TrackSort.artist, child: Text(context.tr('Artiste', 'Artist'))),
              PopupMenuItem(value: TrackSort.added, child: Text(context.tr('Date d\'ajout', 'Date added'))),
              PopupMenuItem(value: TrackSort.duration, child: Text(context.tr('Durée', 'Duration'))),
              PopupMenuItem(value: TrackSort.plays, child: Text(context.tr('Écoutes', 'Plays'))),
            ],
          ),
        ]),
      ),
      Expanded(
        child: Scrollbar(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 120),
            itemExtent: 64,
            itemCount: tracks.length,
            itemBuilder: (context, i) => TrackTile(track: tracks[i], context_: tracks, index: i),
          ),
        ),
      ),
    ]);
  }

  Widget _albumsTab(Library library) {
    final albums = library.albums;
    if (albums.isEmpty) {
      return EmptyState(icon: Icons.album_rounded, title: context.tr('Aucun album', 'No albums'), message: context.tr('Les albums viennent des tags de tes fichiers.', 'Albums come from your files’ tags.'));
    }
    return LayoutBuilder(
      builder: (context, box) => GridView.builder(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 140),
        gridDelegate: coverGridDelegate(context, box.maxWidth - 40, spacing: 16, runSpacing: 20),
        itemCount: albums.length,
        itemBuilder: (context, i) => AlbumCard(album: albums[i]),
      ),
    );
  }

  Widget _artistsTab(Library library) {
    final artists = library.artists;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 120, top: 8),
      itemCount: artists.length,
      itemBuilder: (context, i) {
        final a = artists[i];
        return ListTile(
          leading: Artwork(artwork: a.artwork, size: 52, radius: 26, seed: a.name, icon: Icons.person_rounded),
          title: Text(a.name),
          subtitle: Text(context.tr('${a.albumCount} album(s) · ${a.tracks.length} titre(s)', '${a.albumCount} album(s) · ${a.tracks.length} track(s)')),
          onTap: () => pushPage(context, ArtistScreen(name: a.name)),
        );
      },
    );
  }

  Widget _favoritesTab(Library library) {
    final favs = library.favorites;
    if (favs.isEmpty) {
      return EmptyState(
        icon: Icons.favorite_border_rounded,
        title: context.tr('Pas encore de favoris', 'No favorites yet'),
        message: context.tr('Touche le cœur dans le lecteur pour en ajouter.', 'Tap the heart in the player to add some.'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 120),
      itemCount: favs.length,
      itemBuilder: (context, i) => TrackTile(track: favs[i], context_: favs, index: i),
    );
  }
}

class PlaylistsTab extends StatelessWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final trash = library.trash;
    final genres = library.genres.take(12).toList();
    return ListView(padding: const EdgeInsets.only(bottom: 120), children: [
      ListTile(
        leading: CircleAvatar(child: const Icon(Icons.add_rounded)),
        title: Text(context.tr('Nouvelle playlist', 'New playlist')),
        onTap: () async {
          final name = await promptText(context, title: context.tr('Nouvelle playlist', 'New playlist'), hint: context.tr('Nom', 'Name'), ok: context.tr('Créer', 'Create'));
          if (name != null && name.isNotEmpty) {
            final id = library.createPlaylist(name);
            if (context.mounted) {
              // Ouvre la playlist puis la sélection multiple par-dessus.
              pushPage(context, PlaylistScreen(id: id));
              pushPage(context, TrackPickerScreen(playlistId: id));
            }
          }
        },
      ),
      for (final p in library.playlists)
        ListTile(
          leading: Artwork(artwork: library.resolve(p.trackIds).map((t) => t.artwork).whereType<String>().firstOrNull, size: 52, radius: FloRadius.sm, seed: p.name, icon: Icons.queue_music_rounded),
          title: Text(p.name),
          subtitle: Text(context.tr('${p.trackIds.length} titre(s)', '${p.trackIds.length} track(s)')),
          onTap: () => pushPage(context, PlaylistScreen(id: p.id)),
        ),
      ListTile(
        leading: const CircleAvatar(child: Icon(Icons.file_open_outlined)),
        title: Text(context.tr('Importer une playlist (M3U)', 'Import a playlist (M3U)')),
        onTap: () => importPlaylistM3u(context),
      ),
      SectionHeader(context.tr('Listes intelligentes', 'Smart playlists')),
      ListTile(
        leading: const CircleAvatar(child: Icon(Icons.auto_awesome_motion_rounded)),
        title: Text(context.tr('Nouvelle liste intelligente', 'New smart playlist')),
        subtitle: Text(context.tr('Genre, artiste, écoutes, date d\'ajout, durée…', 'Genre, artist, plays, date added, length…')),
        onTap: () => pushPage(context, const SmartPlaylistEditor()),
      ),
      for (final sp in library.customSmartPlaylists)
        ListTile(
          leading: CircleAvatar(backgroundColor: Theme.of(context).colorScheme.tertiaryContainer, child: const Icon(Icons.auto_awesome_rounded)),
          title: Text(sp.name),
          subtitle: Text(context.tr('${library.evaluateSmart(sp.rules).length} titre(s)', '${library.evaluateSmart(sp.rules).length} track(s)')),
          onTap: () => openCustomSmartPlaylist(context, sp),
        ),
      for (final k in SmartPlaylistKind.values)
        ListTile(
          leading: CircleAvatar(backgroundColor: Theme.of(context).colorScheme.secondaryContainer, child: Icon(smartPlaylistIcon(k))),
          title: Text(smartPlaylistName(context, k)),
          onTap: () => openSmartPlaylist(context, k),
        ),
      if (genres.isNotEmpty) ...[
        SectionHeader(context.tr('Par genre', 'By genre')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final g in genres)
              ActionChip(
                label: Text(g),
                onPressed: () => pushPage(context, TrackListScreen(title: g, icon: Icons.category_rounded, tracksOf: (l) => l.tracks.where((t) => t.genre == g).toList())),
              ),
          ]),
        ),
      ],
      if (trash.isNotEmpty) ...[
        SectionHeader(context.tr('Corbeille (30 jours)', 'Trash (30 days)')),
        for (final p in trash)
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            title: Text(p.name),
            subtitle: Text(context.tr('${p.trackIds.length} titre(s)', '${p.trackIds.length} track(s)')),
            trailing: Wrap(children: [
              IconButton(tooltip: context.tr('Restaurer', 'Restore'), icon: const Icon(Icons.restore_rounded), onPressed: () => library.restorePlaylist(p.id)),
              IconButton(tooltip: context.tr('Supprimer définitivement', 'Delete forever'), icon: const Icon(Icons.delete_forever_rounded), onPressed: () => library.deletePlaylistForever(p.id)),
            ]),
          ),
      ],
    ]);
  }
}

/// Accès aux téléchargements, avec l'avancement quand une file tourne.
class _DownloadsButton extends StatelessWidget {
  const _DownloadsButton();

  @override
  Widget build(BuildContext context) {
    final service = context.watch<AccountsService>();
    final n = service.cloudQueued;
    return IconButton(
      tooltip: context.tr('Téléchargements', 'Downloads'),
      icon: n > 0 ? Badge(label: Text(n > 999 ? '999+' : '$n'), child: const Icon(Icons.downloading_rounded)) : const Icon(Icons.download_for_offline_outlined),
      onPressed: () => pushPage(context, const DownloadsScreen()),
    );
  }
}
