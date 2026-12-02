import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/duplicates.dart';
import '../../core/library.dart';
import '../i18n.dart';
import '../widgets/common.dart';
import '../theme.dart';

/// File de révision des doublons : regroupement non destructif et annulable.
class DuplicatesScreen extends StatelessWidget {
  const DuplicatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final groups = library.duplicates();
    final grouped = library.allTracks.where((t) => t.variantOf != null).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Doublons', 'Duplicates')),
        actions: [
          if (groups.any((g) => g.confidence >= 0.9))
            TextButton(
              onPressed: () {
                for (final g in groups.where((g) => g.confidence >= 0.9)) {
                  library.groupDuplicates(g);
                }
              },
              child: Text(context.tr('Regrouper les évidents', 'Group obvious ones')),
            ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 120), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text(
            context.tr(
                'Regrouper ne supprime aucun fichier : la meilleure version est jouée, les autres restent accessibles dans « Informations ». Les remix, live, slowed… restent séparés.',
                'Grouping never deletes files: the best version plays, others stay available under “Info”. Remixes, live, slowed… stay separate.'),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        if (groups.isEmpty)
          EmptyState(icon: Icons.check_circle_outline_rounded, title: context.tr('Aucun doublon détecté', 'No duplicates found')),
        for (final g in groups) _GroupCard(group: g),
        if (grouped.isNotEmpty) ...[
          SectionHeader(context.tr('Déjà regroupés (${grouped.length})', 'Already grouped (${grouped.length})')),
          for (final t in grouped)
            ListTile(
              leading: Artwork(artwork: t.artwork, size: 44, radius: FloRadius.xs, seed: t.title),
              title: Text(t.title),
              subtitle: Text('${t.displayArtist} · ${t.format.toUpperCase()} · ${formatDuration(t.duration)}'),
              trailing: TextButton(onPressed: () => library.ungroup(t), child: Text(context.tr('Séparer', 'Ungroup'))),
            ),
        ],
      ]),
    );
  }
}

class _GroupCard extends StatefulWidget {
  const _GroupCard({required this.group});
  final DuplicateGroup group;
  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  late int _preferred = widget.group.preferred.id;

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(child: Text(g.preferred.title, style: Theme.of(context).textTheme.titleMedium)),
              Chip(
                label: Text(context.tr('Confiance ${(g.confidence * 100).round()} %', 'Confidence ${(g.confidence * 100).round()}%')),
                backgroundColor: g.confidence >= 0.9 ? scheme.primaryContainer : scheme.tertiaryContainer,
              ),
            ]),
          ),
          RadioGroup<int>(
            groupValue: _preferred,
            onChanged: (v) => setState(() => _preferred = v ?? _preferred),
            child: Column(children: [
              for (final t in g.tracks)
                RadioListTile<int>(
                  value: t.id,
                  title: Text('${t.title} — ${t.displayArtist}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text([
                    t.format.toUpperCase(),
                    if (t.bitrate != null) '${t.bitrate! ~/ 1000} kb/s',
                    formatDuration(t.duration),
                    if (t.id == g.preferred.id) context.tr('suggérée', 'suggested'),
                  ].join(' · ')),
                ),
            ]),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.tonal(
                onPressed: () => context.read<Library>().groupDuplicates(g, preferred: g.tracks.firstWhere((t) => t.id == _preferred)),
                child: Text(context.tr('Regrouper', 'Group')),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
