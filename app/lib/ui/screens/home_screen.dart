import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/models.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/sources_panel.dart';
import '../widgets/mini_player.dart';
import 'accounts_screen.dart';
import 'detail_screens.dart';
import 'smart_import_screen.dart';
import '../theme.dart';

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
    final t = Theme.of(context);
    if (library.isEmpty) {
      // Bibliothèque vide : toutes les sources sont visibles d'emblée.
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 140),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(context.tr('Bienvenue dans FLŌ', 'Welcome to FLŌ'), style: t.textTheme.headlineMedium)),
                    const AccountButton(),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    context.tr('Ajoute ta musique : elle reste sur cet appareil et s\'écoute hors ligne.', 'Add your music: it stays on this device and plays offline.'),
                    style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 20),
                  const SourcesPanel(),
                ]),
              ),
            ),
          ),
        ),
      );
    }
    final recent = library.recentlyAdded.take(12).toList();
    final played = library.recentlyPlayed.take(12).toList();
    final playlists = library.playlists.take(8).toList();
    return Scaffold(
      body: CustomScrollView(slivers: [
        // En-tête qui défile avec la page (pas de barre transparente épinglée
        // qui recouvrirait le contenu en faisant défiler).
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
              child: Row(children: [
                Expanded(
                  child: Text(_greeting(context), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.headlineMedium),
                ),
                if (!isDesktopLayout(context)) Padding(padding: const EdgeInsets.only(right: 4), child: FloLogo(size: 18, color: t.colorScheme.onSurface)),
                const AccountButton(),
              ]),
            ),
          ),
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
                      Artwork(artwork: current.artwork, size: 72, radius: FloRadius.sm, seed: current.title),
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
              _QuickChip(icon: Icons.link_rounded, label: context.tr('Liens', 'Links'), onTap: () => pushPage(context, const SmartImportScreen())),
            ]),
          ),
        ),
        SliverToBoxAdapter(child: SectionHeader(context.tr('Ajouter de la musique', 'Add music'))),
        const SliverToBoxAdapter(child: SourcesPanel(compact: true)),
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
              height: 150 + 14 + 44 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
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
          // Pochette + deux lignes de texte, à la taille de texte choisie.
          height: 140 + 10 + 40 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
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
                  borderRadius: BorderRadius.circular(FloRadius.sm),
                  onTap: () => player.playTrack(tr, context: tracks),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Artwork(artwork: tr.artwork, size: 140, radius: FloRadius.sm, seed: tr.album + tr.title),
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
  Widget build(BuildContext context) =>
      ActionChip(avatar: Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary), label: Text(label), onPressed: onTap);
}
