import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../core/settings.dart';
import '../../platform/window_service.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../screens/now_playing.dart';
import '../theme.dart';
import 'common.dart';
import 'backdrop.dart';
import 'player_widgets.dart';

void openNowPlaying(BuildContext context) => Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, _, _) => const NowPlayingScreen(),
      transitionsBuilder: (_, anim, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ));

/// Mini-lecteur mobile (E6) : au-dessus de la barre d'onglets.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerController, Track?>((p) => p.current);
    if (track == null) return const SizedBox.shrink();
    final player = context.read<PlayerController>();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: GestureDetector(
        onTap: () => openNowPlaying(context),
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -300) openNowPlaying(context);
        },
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -400) player.next();
          if (v > 400) player.previous();
        },
        child: Glass(
          radius: FloRadius.lg,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 4, 5),
              child: Row(children: [
                Hero(tag: 'art', child: Artwork(artwork: track.artwork, size: 42, radius: FloRadius.xs + 1, seed: track.album + track.title)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
                  ]),
                ),
                Consumer<PlayerController>(
                  builder: (context, p, _) => p.loading
                      // Son TikTok en préparation (téléchargement et vérification).
                      ? const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                      : IconButton(
                          tooltip: p.playing ? context.tr('Pause', 'Pause') : context.tr('Lecture', 'Play'),
                          icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 30),
                          onPressed: p.togglePlay,
                        ),
                ),
                IconButton(tooltip: context.tr('Suivant', 'Next'), icon: const Icon(Icons.skip_next_rounded, size: 28), onPressed: player.next),
              ]),
            ),
            ValueListenableBuilder<Duration>(
              valueListenable: player.position,
              builder: (context, pos, _) {
                final d = player.duration.inMilliseconds;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: LinearProgressIndicator(
                    value: d <= 0 ? 0 : (pos.inMilliseconds / d).clamp(0.0, 1.0),
                    minHeight: 2,
                    borderRadius: BorderRadius.circular(1),
                    color: scheme.onSurface.withValues(alpha: 0.8),
                    backgroundColor: scheme.onSurface.withValues(alpha: 0.1),
                  ),
                );
              },
            ),
          ]),
        ),
      ),
    );
  }
}

/// Barre de lecture bureau (Windows) en bas de la fenêtre.
class DesktopPlayerBar extends StatelessWidget {
  const DesktopPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerController, Track?>((p) => p.current);
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      radius: 0,
      border: false,
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant, width: 0.5))),
        child: SizedBox(
          height: 76,
          child: Row(children: [
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: track == null
                  ? Text(context.tr('Choisis un titre pour commencer', 'Pick a track to start'), maxLines: 2, style: TextStyle(color: scheme.onSurfaceVariant))
                  : InkWell(
                      borderRadius: BorderRadius.circular(FloRadius.sm),
                      onTap: () => openNowPlaying(context),
                      child: Row(children: [
                        Artwork(artwork: track.artwork, size: 52, radius: FloRadius.xs + 1, seed: track.album + track.title),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
                          ]),
                        ),
                        const FavoriteButton(),
                      ]),
                    ),
            ),
            const Expanded(
              flex: 4,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                FittedBox(child: TransportControls(size: 40)),
                SeekBar(compact: true),
              ]),
            ),
            // Boutons de droite : affichés selon la place (fenêtre étroite = l'essentiel).
            Expanded(
              flex: 3,
              child: LayoutBuilder(builder: (context, box) {
                final w = box.maxWidth;
                return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (w >= 200) const RemixButton(),
                  if (w >= 330) const SleepButton(),
                  if (w >= 250)
                    IconButton(
                      tooltip: context.tr('Mini-lecteur (Ctrl+Maj+M)', 'Mini player (Ctrl+Shift+M)'),
                      icon: const Icon(Icons.picture_in_picture_alt_rounded),
                      onPressed: () => WindowService.instance.toggleMini(opacity: context.read<Settings>().miniPlayerOpacity),
                    ),
                  IconButton(
                    tooltip: context.tr('File d\'attente', 'Queue'),
                    icon: const Icon(Icons.queue_music_rounded),
                    onPressed: () => showQueuePanel(context),
                  ),
                  if (w >= 150) Flexible(child: VolumeSlider(width: w >= 380 ? 110 : 80)),
                  const SizedBox(width: 8),
                ]);
              }),
            ),
          ]),
        ),
      ),
    );
  }
}

void showQueuePanel(BuildContext context) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'queue',
      barrierColor: Colors.black26,
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 16, 16, 92),
          child: SizedBox(
            width: 400,
            child: Material(
              color: Colors.transparent,
              child: Glass(radius: FloRadius.lg, child: const QueueView()),
            ),
          ),
        ),
      ),
    );

/// Contenu de la fenêtre mini-lecteur Windows (toujours au premier plan).
class MiniWindow extends StatelessWidget {
  const MiniWindow({super.key});

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerController, Track?>((p) => p.current);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Backdrop(
        vivid: true,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (_) => WindowService.instance.startDrag(),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Artwork(artwork: track?.artwork, size: 88, radius: FloRadius.sm, seed: track?.title ?? 'FLŌ'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(track?.title ?? 'FLŌ', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(track?.displayArtist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                  const SizedBox(height: 4),
                  const FittedBox(child: TransportControls(size: 40, full: false)),
                ]),
              ),
              Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.tr('Agrandir', 'Expand'),
                  icon: const Icon(Icons.open_in_full_rounded, size: 18),
                  onPressed: () => WindowService.instance.setMini(false),
                ),
                const FavoriteButton(),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
