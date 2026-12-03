import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../analysis/analysis_service.dart';
import '../../core/library.dart';
import '../../core/settings.dart';
import '../../player/crossfade.dart';
import '../../player/play_queue.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../theme.dart';

/// Barre de progression déplaçable, avec temps écoulé / restant.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key, this.compact = false});
  final bool compact;
  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final duration = context.select<PlayerController, Duration>((p) => p.duration);
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return ValueListenableBuilder<Duration>(
      valueListenable: player.position,
      builder: (context, pos, _) {
        final max = duration.inMilliseconds.toDouble();
        final value = (_drag ?? pos.inMilliseconds.toDouble()).clamp(0.0, max <= 0 ? 1.0 : max);
        final slider = Slider(
          value: max <= 0 ? 0 : value,
          max: max <= 0 ? 1 : max,
          label: formatDuration(Duration(milliseconds: value.round())),
          onChanged: max <= 0 ? null : (v) => setState(() => _drag = v),
          onChangeEnd: (v) {
            player.seek(Duration(milliseconds: v.round()));
            setState(() => _drag = null);
          },
          semanticFormatterCallback: (v) => formatDuration(Duration(milliseconds: v.round())),
        );
        final elapsed = Text(formatDuration(Duration(milliseconds: value.round())), style: style);
        final remaining = Text('-${formatDuration(duration - Duration(milliseconds: value.round()))}', style: style);
        if (widget.compact) {
          return Row(children: [elapsed, Expanded(child: slider), Text(formatDuration(duration), style: style)]);
        }
        return Column(mainAxisSize: MainAxisSize.min, children: [
          slider,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [elapsed, remaining]),
          ),
        ]);
      },
    );
  }
}

/// Précédent / Lecture-Pause / Suivant (+ aléatoire et répétition si [full]).
class TransportControls extends StatelessWidget {
  const TransportControls({super.key, this.size = 64, this.full = true});
  final double size;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerController>();
    final scheme = Theme.of(context).colorScheme;
    final repeatIcon = switch (p.queue.repeat) {
      QueueRepeat.off => Icons.repeat_rounded,
      QueueRepeat.all => Icons.repeat_on_rounded,
      QueueRepeat.one => Icons.repeat_one_on_rounded,
    };
    return Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
      if (full)
        IconButton(
          tooltip: context.tr('Aléatoire', 'Shuffle'),
          isSelected: p.queue.shuffle,
          icon: Icon(Icons.shuffle_rounded, color: scheme.onSurface.withValues(alpha: p.queue.shuffle ? 1 : 0.4)),
          onPressed: p.toggleShuffle,
        ),
      IconButton(
        tooltip: context.tr('Précédent', 'Previous'),
        iconSize: size * 0.55,
        icon: const Icon(Icons.skip_previous_rounded),
        onPressed: p.previous,
      ),
      SizedBox(width: size * 0.15),
      SizedBox.square(
        dimension: size,
        child: IconButton.filled(
          // Bouton rond, discret (pas de grand carré).
          style: IconButton.styleFrom(backgroundColor: scheme.onSurface, foregroundColor: scheme.surface, shape: const CircleBorder()),
          tooltip: p.playing ? context.tr('Pause', 'Pause') : context.tr('Lecture', 'Play'),
          iconSize: size * 0.55,
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: p.loading
                ? SizedBox.square(key: const ValueKey('loading'), dimension: size * 0.4, child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.surface))
                : Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(p.playing)),
          ),
          onPressed: p.togglePlay,
        ),
      ),
      SizedBox(width: size * 0.15),
      IconButton(
        tooltip: context.tr('Suivant', 'Next'),
        iconSize: size * 0.55,
        icon: const Icon(Icons.skip_next_rounded),
        onPressed: p.next,
      ),
      if (full)
        IconButton(
          tooltip: context.tr('Répétition', 'Repeat'),
          icon: Icon(repeatIcon, color: scheme.onSurface.withValues(alpha: p.queue.repeat != QueueRepeat.off ? 1 : 0.4)),
          onPressed: p.cycleRepeat,
        ),
    ]);
  }
}

class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.select<PlayerController, int?>((p) => p.current?.id);
    final library = context.watch<Library>();
    final track = t == null ? null : library.byId(t);
    if (track == null) return const SizedBox(width: 48);
    return IconButton(
      tooltip: track.favorite ? context.tr('Retirer des favoris', 'Remove from favorites') : context.tr('Ajouter aux favoris', 'Add to favorites'),
      icon: Icon(track.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          color: track.favorite ? Theme.of(context).colorScheme.primary : null),
      onPressed: () => library.toggleFavorite(track),
    );
  }
}

class VolumeSlider extends StatelessWidget {
  const VolumeSlider({super.key, this.width = 120});
  final double width;
  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerController>();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: context.tr('Muet', 'Mute'),
        icon: Icon(p.volume == 0 ? Icons.volume_off_rounded : (p.volume < 0.5 ? Icons.volume_down_rounded : Icons.volume_up_rounded)),
        onPressed: () => p.setVolume(p.volume == 0 ? 0.8 : 0),
      ),
      SizedBox(width: width, child: Slider(value: p.volume, onChanged: p.setVolume, semanticFormatterCallback: (v) => '${(v * 100).round()} %')),
    ]);
  }
}

String remixModeName(RemixMode m) => switch (m) {
      RemixMode.original => 'Original',
      RemixMode.smooth => 'Smooth',
      RemixMode.dj => 'DJ',
      RemixMode.cinematic => 'Cinematic',
      RemixMode.smart => 'Smart',
    };

String remixModeDescription(BuildContext context, RemixMode m) => switch (m) {
      RemixMode.original => context.tr('Aucun fondu : lecture classique, sans blanc.', 'No crossfade: classic gapless playback.'),
      RemixMode.smooth => context.tr('Fondu progressif et doux, de la durée choisie.', 'Gentle crossfade of the chosen length.'),
      RemixMode.dj => context.tr('Tempos calés (±8 %) et fondu de 16 temps sur la grille, comme un DJ. 8 temps si les tonalités frottent.',
          'Beat-matched tempos (±8%) and a 16-beat crossfade on the grid, like a DJ. 8 beats if keys clash.'),
      RemixMode.cinematic => context.tr('Long fondu (12 à 25 s) sur l\'outro de la piste, pour les ambiances calmes.',
          'Long crossfade (12–25 s) over the track\'s outro, for calm moods.'),
      RemixMode.smart => context.tr('Choisit à chaque enchaînement : DJ si ça s\'y prête, Cinematic pour le calme, sinon Smooth.',
          'Picks per transition: DJ when it fits, Cinematic for calm, otherwise Smooth.'),
    };

/// Sélecteur des 5 modes AutoRemix, avec description du mode choisi.
class RemixModePicker extends StatelessWidget {
  const RemixModePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in RemixMode.values)
          ChoiceChip(label: Text(remixModeName(m)), selected: s.remixMode == m, onSelected: (_) => s.remixMode = m),
      ]),
      const SizedBox(height: 8),
      Text(remixModeDescription(context, s.remixMode), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ]);
  }
}

/// Bouton AutoRemix : active/désactive (mode Smart par défaut), appui long = réglages.
class RemixButton extends StatelessWidget {
  const RemixButton({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final fading = context.select<PlayerController, bool>((p) => p.isCrossfading);
    final on = s.remixMode != RemixMode.original;
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: on
          ? context.tr('AutoRemix ${remixModeName(s.remixMode)} — appui long pour régler', 'AutoRemix ${remixModeName(s.remixMode)} — long press to adjust')
          : context.tr('AutoRemix désactivé', 'AutoRemix off'),
      isSelected: on,
      icon: Icon(fading ? Icons.blur_on_rounded : Icons.auto_awesome_rounded, color: on ? scheme.primary : null),
      onPressed: () => s.remixMode = on ? RemixMode.original : RemixMode.smart,
      onLongPress: () => showRemixSheet(context),
    );
  }
}

Future<void> showRemixSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => Consumer<Settings>(
        builder: (context, s, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('AutoRemix', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              const RemixModePicker(),
              const SizedBox(height: 16),
              Text(context.tr('Durée du fondu Smooth : ${s.crossfadeSeconds} s', 'Smooth crossfade: ${s.crossfadeSeconds}s')),
              Slider(
                value: s.crossfadeSeconds.toDouble(),
                max: 20,
                divisions: 20,
                label: '${s.crossfadeSeconds} s',
                onChanged: s.remixMode == RemixMode.original ? null : (v) => s.crossfadeSeconds = v.round(),
              ),
            ]),
          ),
        ),
      ),
    );

/// Tempo et tonalité du titre en cours (si analysé), en petit.
class AnalysisBadge extends StatelessWidget {
  const AnalysisBadge({super.key, required this.trackId});
  final int trackId;

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AnalysisService>().of(trackId);
    if (a == null) return const SizedBox.shrink();
    return Text(
      '${a.bpm.round()} BPM · ${a.camelot}',
      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6), letterSpacing: 0.5),
    );
  }
}

/// Minuterie de sommeil.
class SleepButton extends StatelessWidget {
  const SleepButton({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerController>();
    final active = p.sleepMode != SleepMode.off;
    return IconButton(
      tooltip: context.tr('Minuterie de sommeil', 'Sleep timer'),
      isSelected: active,
      icon: Icon(active ? Icons.bedtime_rounded : Icons.bedtime_outlined, color: active ? Theme.of(context).colorScheme.primary : null),
      onPressed: () => _showSleep(context, p),
    );
  }

  Future<void> _showSleep(BuildContext context, PlayerController p) async {
    final remaining = p.sleepRemaining;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(context.tr('Minuterie de sommeil', 'Sleep timer'), style: Theme.of(context).textTheme.titleLarge),
            subtitle: p.sleepMode == SleepMode.timer && remaining != null
                ? Text(context.tr('Arrêt dans ${formatDuration(remaining)}', 'Stops in ${formatDuration(remaining)}'))
                : Text(context.tr('Le volume baisse progressivement avant l\'arrêt.', 'Volume fades out before stopping.')),
          ),
          for (final m in const [5, 15, 30, 45, 60, 90])
            ListTile(leading: const Icon(Icons.timer_outlined), title: Text('$m min'), onTap: () => Navigator.pop(sheet, Duration(minutes: m))),
          ListTile(leading: const Icon(Icons.music_note_rounded), title: Text(context.tr('Fin du titre', 'End of track')), onTap: () => Navigator.pop(sheet, SleepMode.endOfTrack)),
          ListTile(leading: const Icon(Icons.queue_music_rounded), title: Text(context.tr('Fin de la file', 'End of queue')), onTap: () => Navigator.pop(sheet, SleepMode.endOfQueue)),
          if (p.sleepMode != SleepMode.off)
            ListTile(leading: const Icon(Icons.close_rounded), title: Text(context.tr('Désactiver', 'Turn off')), onTap: () => Navigator.pop(sheet, SleepMode.off)),
        ]),
      ),
    );
    if (choice is Duration) p.setSleepTimer(choice);
    if (choice is SleepMode) p.setSleepMode(choice);
  }
}

/// Fond adaptatif : dégradé animé tiré de la pochette.
class AdaptiveBackground extends StatelessWidget {
  const AdaptiveBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AdaptiveTheme>();
    final s = context.watch<Settings>();
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final k = s.colorIntensity;
    final top = Color.lerp(scheme.surface, a.dominant, (dark ? 0.55 : 0.35) * k)!;
    final mid = Color.lerp(scheme.surface, a.accent, (dark ? 0.25 : 0.18) * k)!;
    final bottom = s.themeMode == FloThemeMode.oled ? Colors.black : scheme.surface;
    final duration = s.reduceMotion ? Duration.zero : Duration(milliseconds: (600 * s.animationIntensity).round());
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeInOut,
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, mid, bottom], stops: const [0, 0.45, 1])),
      child: child,
    );
  }
}
