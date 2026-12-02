import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/models.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/track_tile.dart';
import '../playlist_files.dart';
import 'track_picker.dart';
import '../theme.dart';

/// En-tête de collection : pochette, titre, infos, boutons Lire / Aléatoire.
class CollectionHeader extends StatelessWidget {
  const CollectionHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.tracks,
    this.artwork,
    this.icon = Icons.album_rounded,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final List<Track> tracks;
  final String? artwork;
  final IconData icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final player = context.read<PlayerController>();
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final art = Artwork(artwork: artwork, size: wide ? 200 : 220, radius: FloRadius.sm, seed: title, icon: icon);
    final info = Column(
      crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Text(title, style: t.textTheme.headlineMedium, textAlign: wide ? TextAlign.start : TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 6),
        Text(subtitle, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant), textAlign: wide ? TextAlign.start : TextAlign.center),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
          FilledButton.icon(
            onPressed: tracks.isEmpty ? null : () => player.playTracks(tracks, shuffle: false),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(context.tr('Lire', 'Play')),
          ),
          FilledButton.tonalIcon(
            onPressed: tracks.isEmpty ? null : () => player.playTracks(tracks, shuffle: true),
            icon: const Icon(Icons.shuffle_rounded),
            label: Text(context.tr('Aléatoire', 'Shuffle')),
          ),
          ...actions,
        ]),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.end, children: [art, const SizedBox(width: 24), Expanded(child: info)])
          : Column(children: [art, const SizedBox(height: 20), info]),
    );
  }
}

String _summary(BuildContext context, List<Track> tracks) {
  final total = tracks.fold(Duration.zero, (d, t) => d + t.duration);
  return context.tr('${tracks.length} titre(s) · ${formatLongDuration(context, total)}', '${tracks.length} track(s) · ${formatLongDuration(context, total)}');
}

class AlbumScreen extends StatelessWidget {
  const AlbumScreen({super.key, required this.albumKey});
  final String albumKey;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final album = library.albums.where((a) => a.key == albumKey).firstOrNull;
    if (album == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
    final multiDisc = album.tracks.map((t) => t.discNumber ?? 1).toSet().length > 1;
    return Scaffold(
      appBar: AppBar(),
      body: ListView(children: [
        CollectionHeader(
          title: album.title,
          subtitle: [album.artist, if (album.year != null) '${album.year}', _summary(context, album.tracks)].join(' · '),
          tracks: album.tracks,
          artwork: album.artwork,
          actions: [
            IconButton.filledTonal(
              tooltip: context.tr('Ajouter à une playlist', 'Add to playlist'),
              onPressed: () => addToPlaylistDialog(context, album.tracks),
              icon: const Icon(Icons.playlist_add_rounded),
            ),
            Builder(builder: (context) {
              final excluded = album.tracks.every((t) => t.excludedFromRemix);
              return IconButton.filledTonal(
                isSelected: excluded,
                tooltip: excluded
                    ? context.tr('Album exclu d\'AutoRemix (toucher pour réintégrer)', 'Album excluded from AutoRemix (tap to include)')
                    : context.tr('Exclure l\'album d\'AutoRemix (album live, concept…)', 'Exclude album from AutoRemix (live, concept…)'),
                onPressed: () {
                  context.read<Library>().setAlbumExcludedFromRemix(album, !excluded);
                  showSnack(context, excluded
                      ? context.tr('Fondus réactivés pour cet album', 'Crossfades re-enabled for this album')
                      : context.tr('Plus de fondu sur cet album', 'No more crossfades on this album'));
                },
                icon: Icon(excluded ? Icons.link_off_rounded : Icons.auto_awesome_rounded),
              );
            }),
          ],
        ),
        for (var i = 0; i < album.tracks.length; i++) ...[
          if (multiDisc && (i == 0 || album.tracks[i].discNumber != album.tracks[i - 1].discNumber))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Text(context.tr('Disque ${album.tracks[i].discNumber ?? 1}', 'Disc ${album.tracks[i].discNumber ?? 1}'),
                  style: Theme.of(context).textTheme.titleSmall),
            ),
          TrackTile(track: album.tracks[i], context_: album.tracks, index: i, showArtwork: false),
        ],
        const SizedBox(height: 120),
      ]),
    );
  }
}

class ArtistScreen extends StatelessWidget {
  const ArtistScreen({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final artist = library.artistNamed(name);
    if (artist == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
    final albums = library.albums.where((a) => a.artist.toLowerCase() == name.toLowerCase() || a.tracks.any((t) => t.displayArtist.toLowerCase() == name.toLowerCase())).toList();
    final top = (artist.tracks.toList()..sort((a, b) => b.playCount.compareTo(a.playCount))).take(5).toList();
    return Scaffold(
      appBar: AppBar(),
      body: ListView(children: [
        CollectionHeader(
          title: artist.name,
          subtitle: context.tr('${albums.length} album(s) · ${artist.tracks.length} titre(s)', '${albums.length} album(s) · ${artist.tracks.length} track(s)'),
          tracks: artist.tracks,
          artwork: artist.artwork,
          icon: Icons.person_rounded,
        ),
        SectionHeader(context.tr('Populaires', 'Popular')),
        for (var i = 0; i < top.length; i++) TrackTile(track: top[i], context_: top, index: i),
        if (albums.isNotEmpty) ...[
          SectionHeader('Albums'),
          SizedBox(
            height: 220,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: albums.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, i) => AlbumCard(album: albums[i], width: 160),
            ),
          ),
        ],
        SectionHeader(context.tr('Tous les titres', 'All tracks')),
        for (var i = 0; i < artist.tracks.length; i++) TrackTile(track: artist.tracks[i], context_: artist.tracks, index: i),
        const SizedBox(height: 120),
      ]),
    );
  }
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, this.width});
  final Album album;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(FloRadius.sm),
        onTap: () => pushPage(context, AlbumScreen(albumKey: album.key)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Artwork(artwork: album.artwork, size: width, radius: FloRadius.sm, seed: album.title),
          const SizedBox(height: 8),
          Text(album.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
          Text(album.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class PlaylistScreen extends StatelessWidget {
  const PlaylistScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final pl = library.playlist(id);
    if (pl == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
    final tracks = library.resolve(pl.trackIds);
    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(
          tooltip: context.tr('Ajouter des titres', 'Add tracks'),
          icon: const Icon(Icons.playlist_add_rounded),
          onPressed: () => pushPage(context, TrackPickerScreen(playlistId: id)),
        ),
        IconButton(
          tooltip: context.tr('Exporter (M3U)', 'Export (M3U)'),
          icon: const Icon(Icons.ios_share_rounded),
          onPressed: () => exportPlaylistM3u(context, id),
        ),
        IconButton(
          tooltip: context.tr('Renommer', 'Rename'),
          icon: const Icon(Icons.edit_rounded),
          onPressed: () async {
            final name = await promptText(context, title: context.tr('Renommer', 'Rename'), initial: pl.name, ok: 'OK');
            if (name != null && name.isNotEmpty) library.renamePlaylist(id, name);
          },
        ),
        IconButton(
          tooltip: context.tr('Supprimer', 'Delete'),
          icon: const Icon(Icons.delete_outline_rounded),
          onPressed: () {
            library.trashPlaylist(id);
            Navigator.pop(context);
            showSnack(context, context.tr('Playlist placée dans la corbeille (30 jours)', 'Playlist moved to trash (30 days)'),
                action: context.tr('Annuler', 'Undo'), onAction: () => library.restorePlaylist(id));
          },
        ),
      ]),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: CollectionHeader(
            title: pl.name,
            subtitle: _summary(context, tracks),
            tracks: tracks,
            artwork: tracks.map((t) => t.artwork).whereType<String>().firstOrNull,
            icon: Icons.queue_music_rounded,
          ),
        ),
        if (tracks.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.playlist_add_rounded,
              title: context.tr('Playlist vide', 'Empty playlist'),
              message: context.tr('Choisis plusieurs titres d\'un coup, ou ajoute-les depuis leur menu.', 'Pick several tracks at once, or add them from their menu.'),
              action: context.tr('Ajouter des titres', 'Add tracks'),
              onAction: () => pushPage(context, TrackPickerScreen(playlistId: id)),
            ),
          ),
        SliverReorderableList(
          itemCount: tracks.length,
          onReorderItem: (from, to) {
            final ids = List.of(pl.trackIds);
            final item = ids.removeAt(from);
            ids.insert(to, item);
            library.setPlaylistTracks(id, ids);
          },
          itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
            key: ValueKey('${tracks[i].id}-$i'),
            index: i,
            child: TrackTile(track: tracks[i], context_: tracks, index: i, playlistId: id),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ]),
    );
  }
}

class TrackListScreen extends StatelessWidget {
  const TrackListScreen({
    super.key,
    required this.title,
    required this.tracksOf,
    this.icon = Icons.queue_music_rounded,
    this.emptyMessage,
    this.appBarActions = const [],
  });
  final String title;
  final List<Widget> appBarActions;
  final List<Track> Function(Library) tracksOf;
  final IconData icon;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) {
    final tracks = tracksOf(context.watch<Library>());
    return Scaffold(
      appBar: AppBar(actions: appBarActions),
      body: ListView(children: [
        CollectionHeader(
          title: title,
          subtitle: _summary(context, tracks),
          tracks: tracks,
          artwork: tracks.map((t) => t.artwork).whereType<String>().firstOrNull,
          icon: icon,
          actions: [
            if (tracks.isNotEmpty)
              IconButton.filledTonal(
                tooltip: context.tr('Enregistrer comme playlist', 'Save as playlist'),
                onPressed: () {
                  context.read<Library>().createPlaylist(title, tracks.map((t) => t.id).toList());
                  showSnack(context, context.tr('Playlist créée', 'Playlist created'));
                },
                icon: const Icon(Icons.save_alt_rounded),
              ),
          ],
        ),
        if (tracks.isEmpty) EmptyState(icon: icon, title: context.tr('Rien pour l\'instant', 'Nothing yet'), message: emptyMessage),
        for (var i = 0; i < tracks.length; i++) TrackTile(track: tracks[i], context_: tracks, index: i),
        const SizedBox(height: 120),
      ]),
    );
  }
}

String smartPlaylistName(BuildContext context, SmartPlaylistKind k) => switch (k) {
      SmartPlaylistKind.recentlyAdded => context.tr('Ajouts récents', 'Recently added'),
      SmartPlaylistKind.mostPlayed => context.tr('Les plus écoutés', 'Most played'),
      SmartPlaylistKind.neverPlayed => context.tr('Jamais écoutés', 'Never played'),
      SmartPlaylistKind.forgotten => context.tr('Pépites oubliées', 'Forgotten gems'),
      SmartPlaylistKind.favorites => context.tr('Favoris', 'Favorites'),
      SmartPlaylistKind.longTracks => context.tr('Longs formats', 'Long tracks'),
    };

IconData smartPlaylistIcon(SmartPlaylistKind k) => switch (k) {
      SmartPlaylistKind.recentlyAdded => Icons.new_releases_rounded,
      SmartPlaylistKind.mostPlayed => Icons.trending_up_rounded,
      SmartPlaylistKind.neverPlayed => Icons.explore_rounded,
      SmartPlaylistKind.forgotten => Icons.history_rounded,
      SmartPlaylistKind.favorites => Icons.favorite_rounded,
      SmartPlaylistKind.longTracks => Icons.timelapse_rounded,
    };

void openSmartPlaylist(BuildContext context, SmartPlaylistKind k) => pushPage(
      context,
      TrackListScreen(title: smartPlaylistName(context, k), icon: smartPlaylistIcon(k), tracksOf: (l) => l.smartPlaylist(k)),
    );
