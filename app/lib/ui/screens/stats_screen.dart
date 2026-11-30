import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/settings.dart';
import '../i18n.dart';
import '../widgets/common.dart';
import '../widgets/track_tile.dart';

/// Statistiques personnelles, calculées localement (30 derniers jours).
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final keep = context.select<Settings, bool>((s) => s.keepHistory);
    final stats = library.stats();
    final t = Theme.of(context);
    final maxDay = stats.byDay.fold(1, (m, v) => v > m ? v : m);
    final days = List.generate(7, (i) => DateTime.now().subtract(Duration(days: 6 - i)));
    final dayLetters = context.isEnglish ? const ['M', 'T', 'W', 'T', 'F', 'S', 'S'] : const ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Statistiques', 'Stats'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 140), children: [
        if (!keep)
          Card(
            child: ListTile(
              leading: const Icon(Icons.visibility_off_rounded),
              title: Text(context.tr('Historique désactivé', 'History is off')),
              subtitle: Text(context.tr('Active l\'historique d\'écoute dans les réglages pour suivre tes statistiques.', 'Turn on listening history in settings to track your stats.')),
            ),
          ),
        Row(children: [
          Expanded(child: _Tile(label: context.tr('Temps d\'écoute (30 j)', 'Listening time (30d)'), value: formatLongDuration(context, stats.totalListened))),
          const SizedBox(width: 12),
          Expanded(child: _Tile(label: context.tr('Écoutes', 'Plays'), value: '${stats.playCount}')),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _Tile(label: context.tr('Titres', 'Tracks'), value: '${library.tracks.length}')),
          const SizedBox(width: 12),
          Expanded(child: _Tile(label: context.tr('Favoris', 'Favorites'), value: '${library.favorites.length}')),
        ]),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('7 derniers jours (minutes)', 'Last 7 days (minutes)'), style: t.textTheme.titleSmall),
              const SizedBox(height: 16),
              SizedBox(
                height: 140,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Tooltip(
                        message: '${stats.byDay[i]} min',
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Text('${stats.byDay[i]}', style: t.textTheme.labelSmall),
                          const SizedBox(height: 4),
                          Container(
                            height: 100 * stats.byDay[i] / maxDay + 2,
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                              color: i == 6 ? t.colorScheme.primary : t.colorScheme.primary.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(dayLetters[days[i].weekday - 1], style: t.textTheme.labelSmall),
                        ]),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ),
        if (stats.topArtists.isNotEmpty) ...[
          SectionHeader(context.tr('Artistes les plus écoutés', 'Top artists')),
          for (final (name, count) in stats.topArtists.take(5))
            ListTile(title: Text(name), trailing: Text(context.tr('$count écoutes', '$count plays'))),
        ],
        if (stats.topTracks.isNotEmpty) ...[
          SectionHeader(context.tr('Titres les plus écoutés', 'Top tracks')),
          for (final (track, count) in stats.topTracks)
            TrackTile(
              track: track,
              context_: stats.topTracks.map((e) => e.$1).toList(),
              trailing: Text(context.tr('$count×', '$count×')),
            ),
        ],
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: t.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(label, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}
