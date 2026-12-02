import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/lyrics.dart';
import '../../core/models.dart';
import '../../core/settings.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../widgets/common.dart';
import '../widgets/backdrop.dart';
import '../widgets/player_widgets.dart';
import '../widgets/track_tile.dart';
import '../theme.dart';

enum _Panel { none, queue, lyrics }

/// Lecteur plein écran (E4) : la pochette occupe tout l'écran, on la fait
/// glisser pour changer de titre ; titre en très grand par-dessus.
/// Sur grand écran, la file ou les paroles s'affichent à droite.
class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});
  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  _Panel _panel = _Panel.none;

  void _toggle(_Panel p) => setState(() => _panel = _panel == p ? _Panel.none : p);

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerController, Track?>((p) => p.current);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final scheme = Theme.of(context).colorScheme;
    Widget body;
    if (track == null) {
      body = Backdrop(child: SafeArea(child: Column(children: [_topBar(context, null), Expanded(child: EmptyState(icon: Icons.music_off_rounded, title: context.tr('Rien en lecture', 'Nothing playing')))])));
    } else if (!wide && _panel != _Panel.none) {
      body = Backdrop(vivid: true, child: SafeArea(child: Column(children: [_topBar(context, track), Expanded(child: _compactPanel(context, track))])));
    } else {
      final stage = _Stage(
        topBar: _topBar(context, track),
        // Grand écran : titre et commandes sur une largeur confortable, centrés.
        info: Center(
          heightFactor: 1,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: _info(context, track)),
        ),
      );
      body = wide
          ? Row(children: [
              Expanded(child: stage),
              if (_panel != _Panel.none) SizedBox(width: 420, child: Backdrop(vivid: true, child: SafeArea(child: _panelView(context, track)))),
            ])
          : stage;
    }
    return Scaffold(
      backgroundColor: scheme.surface,
      body: GestureDetector(
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 600) Navigator.maybePop(context);
        },
        child: body,
      ),
    );
  }

  Widget _topBar(BuildContext context, Track? track) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          IconButton(
            tooltip: context.tr('Réduire', 'Minimize'),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
            onPressed: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Column(children: [
              Text(context.tr('EN LECTURE', 'NOW PLAYING'), style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 2, fontWeight: FontWeight.w700)),
              if (track != null && track.album.isNotEmpty)
                Text(track.album, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium),
            ]),
          ),
          if (track != null)
            IconButton(
              tooltip: context.tr('Plus d\'options', 'More options'),
              icon: const Icon(Icons.more_horiz_rounded),
              onPressed: () => showTrackMenu(context, track),
            )
          else
            const SizedBox(width: 48),
        ]),
      );

  /// Bloc du bas : grand titre, artiste, progression, commandes.
  Widget _info(BuildContext context, Track track) {
    final t = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                track.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.textTheme.displaySmall?.copyWith(fontSize: wide ? 48 : 34, height: 1.05, fontWeight: FontWeight.w700, letterSpacing: -0.9),
              ),
              const SizedBox(height: 6),
              Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onSurface.withValues(alpha: 0.7))),
              AnalysisBadge(trackId: track.id),
            ]),
          ),
          const FavoriteButton(),
        ]),
      ),
      const SizedBox(height: 12),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: SeekBar()),
      const SizedBox(height: 4),
      const Center(child: TransportControls(size: 72)),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        IconButton(
          tooltip: context.tr('Paroles', 'Lyrics'),
          isSelected: _panel == _Panel.lyrics,
          icon: const Icon(Icons.lyrics_outlined),
          selectedIcon: const Icon(Icons.lyrics_rounded),
          onPressed: () => _toggle(_Panel.lyrics),
        ),
        const RemixButton(),
        const SleepButton(),
        if (wide) const VolumeSlider(),
        IconButton(
          tooltip: context.tr('File d\'attente', 'Queue'),
          isSelected: _panel == _Panel.queue,
          icon: const Icon(Icons.queue_music_rounded),
          onPressed: () => _toggle(_Panel.queue),
        ),
      ]),
      const SizedBox(height: 8),
    ]);
  }

  Widget _compactPanel(BuildContext context, Track track) => Column(children: [
        ListTile(
          leading: Artwork(artwork: track.artwork, size: 48, radius: FloRadius.xs, seed: track.title),
          title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(track.displayArtist, maxLines: 1),
          trailing: const FavoriteButton(),
        ),
        Expanded(child: _panelView(context, track)),
        const SeekBar(compact: true),
        TransportControls(size: 56, full: _panel == _Panel.queue),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          IconButton(isSelected: _panel == _Panel.lyrics, icon: const Icon(Icons.lyrics_outlined), selectedIcon: const Icon(Icons.lyrics_rounded), onPressed: () => _toggle(_Panel.lyrics)),
          const RemixButton(),
          IconButton(isSelected: _panel == _Panel.queue, icon: const Icon(Icons.queue_music_rounded), onPressed: () => _toggle(_Panel.queue)),
        ]),
      ]);

  Widget _panelView(BuildContext context, Track track) => switch (_panel) {
        _Panel.queue => const QueueView(),
        _Panel.lyrics => LyricsView(track: track),
        _Panel.none => const SizedBox(),
      };
}

/// Scène : carrousel de pochettes plein cadre + voiles + contenu par-dessus.
class _Stage extends StatelessWidget {
  const _Stage({required this.topBar, required this.info});
  final Widget topBar;
  final Widget info;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final base = Theme.of(context).brightness == Brightness.dark ? Colors.black : surface;
    return Stack(fit: StackFit.expand, children: [
      const ArtworkCarousel(),
      // Voiles : lisibilité en haut et fondu profond sous le texte.
      IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [base.withValues(alpha: 0.55), base.withValues(alpha: 0), base.withValues(alpha: 0), base.withValues(alpha: 0.85), base],
              stops: const [0, 0.18, 0.4, 0.68, 1],
            ),
          ),
        ),
      ),
      SafeArea(
        child: Column(children: [
          topBar,
          const Spacer(),
          info,
        ]),
      ),
    ]);
  }
}

/// Pochettes de la file en plein cadre : glisser à gauche ou à droite change
/// de titre ; un changement venu d'ailleurs fait défiler le carrousel.
class ArtworkCarousel extends StatefulWidget {
  const ArtworkCarousel({super.key});
  @override
  State<ArtworkCarousel> createState() => _ArtworkCarouselState();
}

class _ArtworkCarouselState extends State<ArtworkCarousel> {
  late final PlayerController _player = context.read<PlayerController>();
  late final PageController _pages = PageController(initialPage: _player.queue.index.clamp(0, 1 << 30));
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _player.addListener(_sync);
  }

  @override
  void dispose() {
    _player.removeListener(_sync);
    _pages.dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted || _dragging || !_pages.hasClients) return;
    final target = _player.queue.index;
    final current = _pages.page?.round() ?? target;
    if (target < 0 || target == current) return;
    if ((target - current).abs() > 2 || context.read<Settings>().reduceMotion) {
      _pages.jumpToPage(target);
    } else {
      _pages.animateToPage(target, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = context.select<PlayerController, List<int>>((p) => p.queue.items);
    final library = context.read<Library>();
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollStartNotification && n.dragDetails != null) _dragging = true;
        if (n is ScrollEndNotification && _dragging) {
          _dragging = false;
          final i = _pages.page?.round();
          if (i != null && i != _player.queue.index) _player.jumpTo(i);
        }
        return false;
      },
      child: PageView.builder(
        controller: _pages,
        itemCount: items.length,
        itemBuilder: (context, i) {
          final t = library.byId(items[i]);
          return AnimatedBuilder(
            animation: _pages,
            builder: (context, child) {
              // Léger effet de profondeur pendant le glissement.
              final page = _pages.hasClients && _pages.position.haveDimensions ? (_pages.page ?? i.toDouble()) : i.toDouble();
              final d = (page - i).abs().clamp(0.0, 1.0);
              return Transform.scale(scale: 1 - d * 0.06, child: Opacity(opacity: 1 - d * 0.4, child: child));
            },
            child: Artwork(artwork: t?.artwork, fill: true, radius: 0, seed: (t?.album ?? '') + (t?.title ?? '')),
          );
        },
      ),
    );
  }
}

/// File d'attente (E5) : en cours, à suivre, réordonnable.
class QueueView extends StatelessWidget {
  const QueueView({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerController>();
    final library = context.read<Library>();
    final items = p.queue.items;
    final start = p.queue.index + 1;
    final current = p.current;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
        child: Row(children: [
          Expanded(child: Text(context.tr('À suivre', 'Up next'), style: Theme.of(context).textTheme.titleLarge)),
          if (items.length > start)
            TextButton(onPressed: p.clearQueue, child: Text(context.tr('Vider', 'Clear'))),
        ]),
      ),
      if (current != null)
        ListTile(
          leading: Artwork(artwork: current.artwork, size: 44, radius: FloRadius.xs, seed: current.title),
          title: Text(current.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
          subtitle: Text(context.tr('En cours · ${current.displayArtist}', 'Now playing · ${current.displayArtist}'), maxLines: 1),
        ),
      Expanded(
        child: items.length <= start
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    context.read<Settings>().smartQueue
                        ? context.tr('Smart Queue proposera des titres proches à la fin.', 'Smart Queue will suggest similar tracks at the end.')
                        : context.tr('La file est vide.', 'The queue is empty.'),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ReorderableListView.builder(
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: items.length - start,
                onReorderItem: (from, to) => p.moveInQueue(start + from, start + to),
                itemBuilder: (context, i) {
                  final pos = start + i;
                  final t = library.byId(items[pos]);
                  return Dismissible(
                    key: ValueKey('q$pos-${items[pos]}'),
                    direction: DismissDirection.endToStart,
                    background: Container(color: Theme.of(context).colorScheme.errorContainer, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete_outline_rounded)),
                    onDismissed: (_) => p.removeFromQueue(pos),
                    child: ListTile(
                      leading: Artwork(artwork: t?.artwork, size: 44, radius: FloRadius.xs, seed: t?.title ?? ''),
                      title: Text(t?.title ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(t?.displayArtist ?? '', maxLines: 1),
                      onTap: () => p.jumpTo(pos),
                      trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

/// Paroles synchronisées (LRC) ou texte brut ; rien si aucune source.
class LyricsView extends StatefulWidget {
  const LyricsView({super.key, required this.track});
  final Track track;
  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  int _active = -1;
  Lyrics? _lyrics;
  int? _for;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_for != widget.track.id) {
      _for = widget.track.id;
      _lyrics = Lyrics.parse(widget.track.lyrics);
      _keys.clear();
      _active = -1;
    }
    final lyrics = _lyrics;
    final t = Theme.of(context);
    if (lyrics == null) {
      return EmptyState(
        icon: Icons.lyrics_outlined,
        title: context.tr('Pas de paroles', 'No lyrics'),
        message: context.tr('Ajoute un fichier .lrc portant le même nom que le titre, ou des paroles dans ses tags.',
            'Add a .lrc file with the same name as the track, or lyrics in its tags.'),
      );
    }
    final player = context.read<PlayerController>();
    return ValueListenableBuilder<Duration>(
      valueListenable: player.position,
      builder: (context, pos, _) {
        final idx = lyrics.indexAt(pos);
        if (idx != _active && lyrics.synced) {
          _active = idx;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final ctx = _keys[idx]?.currentContext;
            if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.4, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
          });
        }
        return ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
          itemCount: lyrics.lines.length,
          itemBuilder: (context, i) {
            final line = lyrics.lines[i];
            final active = i == idx;
            final past = lyrics.synced && i < idx;
            return InkWell(
              key: _keys.putIfAbsent(i, GlobalKey.new),
              onTap: line.time == null ? null : () => player.seek(line.time!),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 250),
                  style: (lyrics.synced ? t.textTheme.headlineSmall : t.textTheme.titleMedium)!.copyWith(
                    fontWeight: FontWeight.w700,
                    color: !lyrics.synced
                        ? t.colorScheme.onSurface
                        : active
                            ? t.colorScheme.onSurface
                            : t.colorScheme.onSurface.withValues(alpha: past ? 0.35 : 0.5),
                  ),
                  child: Text(line.text.isEmpty ? '♪' : line.text),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
