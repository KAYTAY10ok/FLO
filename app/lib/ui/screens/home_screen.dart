import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/models.dart';
import '../../core/settings.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../import_actions.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';
import 'detail_screens.dart';

/// Accueil (E1) : reprendre, ajouts récents, playlists, listes intelligentes.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  String _greeting(BuildContext context) {
    final h = DateTime.now().hour;
    if (h < 5) return context.tr('Bonne nuit', 'Good night');
    if (h < 12) return context.tr('Bonjour', 'Good morning');
    if (h < 18) return context.tr('Bon après-midi', 'Good afternoon');
    return context.tr('Bonsoir', 'Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final player = context.read<PlayerController>();
    final current = context.select<PlayerController, Track?>((p) => p.current);
    final recs = context.select<Settings, bool>((s) => s.recommendations);
    final t = Theme.of(context);
    if (library.isEmpty) {
      return Scaffold(
        body: SafeArea(
          child: EmptyState(
            icon: Icons.waving_hand_rounded,
            title: context.tr('Bienvenue dans FLŌ', 'Welcome to FLŌ'),
            message: context.tr('Toute ta musique. Sans frontières. Sans interruption.\nCommence par importer tes fichiers : ils restent sur cet appareil.',
                'All your music. No borders. No interruptions.\nStart by importing your files: they stay on this device.'),
            action: context.tr('Importer de la musique', 'Import music'),
            onAction: () => importFiles(context),
          ),
        ),
      );
    }
    final recent = library.recentlyAdded.take(12).toList();
    final played = library.recentlyPlayed.take(12).toList();
    final playlists = library.playlists.take(8).toList();
    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar.large(
          title: Text(_greeting(context)),
          actions: [
            Padding(padding: const EdgeInsets.only(right: 16), child: FloLogo(size: 20, color: t.colorScheme.primary)),
          ],
        ),
        if (current != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => openNowPlaying(context),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Artwork(artwork: current.artwork, size: 72, radius: 12, seed: current.title),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(context.tr('Reprendre l\'écoute', 'Continue listening'), style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.primary)),
                          Text(current.title, style: t.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(current.displayArtist, style: t.textTheme.bodyMedium, maxLines: 1),
                        ]),
                      ),
                      Consumer<PlayerController>(
                        builder: (context, p, _) => IconButton.filled(
                          iconSize: 30,
                          icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                          onPressed: p.togglePlay,
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Wrap(spacing: 10, runSpacing: 10, children: [
              _QuickChip(icon: Icons.shuffle_rounded, label: context.tr('Mix aléatoire', 'Shuffle mix'), onTap: () => player.playTracks(library.tracks, shuffle: true)),
              _QuickChip(icon: Icons.favorite_rounded, label: context.tr('Favoris', 'Favorites'), onTap: () => openSmartPlaylist(context, SmartPlaylistKind.favorites)),
              _QuickChip(icon: Icons.trending_up_rounded, label: context.tr('Les plus écoutés', 'Most played'), onTap: () => openSmartPlaylist(context, SmartPlaylistKind.mostPlayed)),
              if (recs) _QuickChip(icon: Icons.history_rounded, label: context.tr('Pépites oubliées', 'Forgotten gems'), onTap: () => openSmartPlaylist(context, SmartPlaylistKind.forgotten)),
            ]),
          ),
        ),
        if (played.isNotEmpty) ..._carousel(context, context.tr('Écoutés récemment', 'Recently played'), played),
        ..._carousel(context, context.tr('Ajouts récents', 'Recently added'), recent,
            onMore: () => openSmartPlaylist(context, SmartPlaylistKind.recentlyAdded)),
        if (playlists.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionHeader(context.tr('Tes playlists', 'Your playlists'))),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 360, mainAxisExtent: 64, crossAxisSpacing: 10, mainAxisSpacing: 10),
              delegate: SliverChildBuilderDelegate(
                childCount: playlists.length,
                (context, i) {
                  final p = playlists[i];
                  return Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => pushPage(context, PlaylistScreen(id: p.id)),
                      child: Row(children: [
                        Artwork(artwork: library.resolve(p.trackIds).map((t) => t.artwork).whereType<String>().firstOrNull, size: 64, radius: 0, seed: p.name, icon: Icons.queue_music_rounded),
                        const SizedBox(width: 12),
                        Expanded(child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall)),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
        if (library.albums.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionHeader('Albums')),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: library.albums.length.clamp(0, 20),
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (context, i) => AlbumCard(album: library.albums[i], width: 150),
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 140)),
      ]),
    );
  }

  List<Widget> _carousel(BuildContext context, String title, List<Track> tracks, {VoidCallback? onMore}) {
    final player = context.read<PlayerController>();
    return [
      SliverToBoxAdapter(child: SectionHeader(title, action: onMore == null ? null : context.tr('Tout voir', 'See all'), onAction: onMore)),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 200,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: tracks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final tr = tracks[i];
              return SizedBox(
                width: 140,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => player.playTrack(tr, context: tracks),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Artwork(artwork: tr.artwork, size: 140, radius: 14, seed: tr.album + tr.title),
                    const SizedBox(height: 6),
                    Text(tr.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                    Text(tr.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    ];
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionChip(avatar: Icon(icon, size: 18), label: Text(label), onPressed: onTap);
}
