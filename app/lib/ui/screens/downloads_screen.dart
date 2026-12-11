
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/accounts_service.dart';
import '../../core/library.dart';
import '../../core/models.dart';
import '../../core/storage.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../theme.dart';
import 'add_screen.dart' show OfflineCountPicker;
import '../../core/device.dart';

/// Au-delà, le téléchargement demande confirmation.
const bigDownloadBytes = 10 * 1024 * 1024 * 1024;

/// Sons en ligne pas encore téléchargés, les plus récents d'abord.
List<Track> onlineOnly(Library library) {
  // Recalculé seulement quand la bibliothèque change (20 000 sons à trier).
  final c = _online;
  if (c != null && identical(c.$1, library) && c.$2 == library.revision) return c.$3;
  final list = List<Track>.unmodifiable(library.tracks.where(library.isCloud).toList()..sort((a, b) => b.addedAt.compareTo(a.addedAt)));
  _online = (library, library.revision, list);
  return list;
}

(Library, int, List<Track>)? _online;

/// Place utilisable sur l'appareil (1 Go toujours gardé libre) ; null si inconnue.
Future<int?> deviceRoom(Library library) async {
  final free = await freeDiskSpace(library.paths.musicDir.path);
  return free == null ? null : free - minDeviceFreeBytes;
}

/// Lance le téléchargement de [tracks] après les vérifications d'espace :
/// pas assez de place → propose ceux qui tiennent ; plus de 10 Go → demande
/// confirmation ; limite d'espace de FLŌ relevée si l'utilisateur accepte.
Future<void> confirmDownload(BuildContext context, List<Track> tracks) async {
  final service = context.read<AccountsService>();
  final library = context.read<Library>();
  final settings = library.settings;
  var todo = tracks.where(library.isCloud).toList();
  if (todo.isEmpty) return;
  final room = await deviceRoom(library);
  if (!context.mounted) return;
  var need = service.estimateBytes(todo);

  // Pas assez de place sur l'appareil : seulement ceux qui tiennent.
  if (room != null && need > room) {
    var fit = 0;
    var size = 0;
    for (final t in todo) {
      final s = service.estimateBytes([t]);
      if (size + s > room) break;
      size += s;
      fit++;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(context.tr('Pas assez de place', 'Not enough space')),
        content: Text(fit == 0
            ? context.tr('Il faut ≈ ${formatBytes(need)} et l\'appareil n\'a plus de place libre (1 Go est toujours gardé).',
                'About ${formatBytes(need)} is needed and the device has no free space left (1 GB is always kept).')
            : context.tr(
                'Il faut ≈ ${formatBytes(need)}, il reste ${formatBytes(room < 0 ? 0 : room)} (1 Go est toujours gardé). Télécharger les $fit plus récents, qui tiennent ?',
                'About ${formatBytes(need)} is needed, ${formatBytes(room < 0 ? 0 : room)} is left (1 GB is always kept). Download the $fit most recent ones that fit?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
          if (fit > 0) FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Télécharger $fit', 'Download $fit'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    todo = todo.take(fit).toList();
    need = size;
  }

  // Limite d'espace de FLŌ (réglages) : relevée pour ce téléchargement.
  final limit = library.storageLimitBytes;
  final used = library.libraryUsedBytes;
  int? newLimitGb;
  if (limit != null && used + need > limit) newLimitGb = ((used + need) / (1024 * 1024 * 1024)).ceil() + 1;

  if (need > bigDownloadBytes || newLimitGb != null) {
    final left = room == null ? null : room - need;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(need > bigDownloadBytes ? context.tr('Gros téléchargement', 'Large download') : context.tr('Limite d\'espace', 'Storage limit')),
        content: Text([
          context.tr('${todo.length} sons · ≈ ${formatBytes(need)}.', '${todo.length} sounds · about ${formatBytes(need)}.'),
          if (left != null) context.tr('Il restera ≈ ${formatBytes(left)} libres.', 'About ${formatBytes(left)} will be left.'),
          if (newLimitGb != null)
            context.tr('La limite d\'espace de FLŌ (${settings.storageLimitGb} Go) sera relevée à $newLimitGb Go.',
                'FLŌ\'s storage limit (${settings.storageLimitGb} GB) will be raised to $newLimitGb GB.'),
          if (todo.length > 300)
            context.tr('Ça peut prendre plusieurs heures : garde FLŌ ouvert, la file reprend toute seule à chaque ouverture.',
                'This can take hours: keep FLŌ open, the queue resumes on its own each time you open it.'),
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Télécharger', 'Download'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  if (newLimitGb != null) settings.storageLimitGb = newLimitGb;
  if (service.downloadsPaused) service.pauseDownloads(false);
  service.downloadSounds(todo);
  showSnack(context, context.tr('${todo.length} son(s) ajouté(s) aux téléchargements', '${todo.length} sound(s) added to downloads'));
}

/// Téléchargements : tout ou une sélection de sons pour l'écoute hors ligne,
/// avec l'espace nécessaire, l'avancement, la pause et la reprise.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  int? _free;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final free = await freeDiskSpace(context.read<Library>().paths.musicDir.path);
    if (mounted) setState(() => _free = free);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final library = context.watch<Library>();
    final service = context.watch<AccountsService>();
    final online = onlineOnly(library);
    final offline = library.tracks.where((x) => library.cloudOf(x.id) != null && !library.isCloud(x)).length;
    final queued = service.cloudQueued;
    final done = service.cloudDone;
    final failed = service.failedDownloads;
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Téléchargements', 'Downloads'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        // Où en est-on.
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('$offline sons sur l\'appareil', '$offline sounds on this device'), style: t.textTheme.titleLarge),
              const SizedBox(height: 2),
              Text(context.tr('${online.length} en ligne seulement (écoutés par Internet)', '${online.length} online only (streamed)'), style: muted),
              const SizedBox(height: 8),
              Text(
                [
                  context.tr('FLŌ utilise ${formatBytes(library.libraryUsedBytes)}', 'FLŌ uses ${formatBytes(library.libraryUsedBytes)}'),
                  if (_free != null) context.tr('libre : ${formatBytes(_free!)}', 'free: ${formatBytes(_free!)}'),
                ].join(' · '),
                style: muted,
              ),
            ]),
          ),
        ),

        if (queued > 0 || service.downloadStalled != null) ...[
          const SizedBox(height: 8),
          Card(
            key: const ValueKey('download-progress'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  service.downloadStalled != null
                      ? context.tr('En attente', 'Waiting')
                      : service.downloadsPaused
                          ? context.tr('En pause', 'Paused')
                          : context.tr('Téléchargement en cours', 'Downloading'),
                  style: t.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: done + queued == 0 ? null : done / (done + queued), borderRadius: BorderRadius.circular(4)),
                const SizedBox(height: 6),
                Text(context.tr('$done fait(s) · $queued restant(s)', '$done done · $queued left'), style: muted),
                if (service.downloadStalled != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(service.downloadStalled!, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error)),
                  ),
                if (isPhone)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                        context.tr('Garde FLŌ ouvert (l\'écran reste allumé) : le téléphone met en pause les apps en arrière-plan. La file reprend toute seule à la prochaine ouverture.',
                            'Keep FLŌ open (the screen stays on): the phone pauses background apps. The queue resumes on its own next time.'),
                        style: muted),
                  ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (service.downloadsPaused || service.downloadStalled != null)
                    FilledButton.icon(
                      onPressed: () => service.pauseDownloads(false),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(context.tr('Reprendre', 'Resume')),
                    )
                  else
                    FilledButton.tonalIcon(
                      onPressed: () => service.pauseDownloads(true),
                      icon: const Icon(Icons.pause_rounded),
                      label: Text(context.tr('Pause', 'Pause')),
                    ),
                  TextButton.icon(
                    onPressed: service.cancelSoundDownloads,
                    icon: const Icon(Icons.stop_rounded),
                    label: Text(context.tr('Tout arrêter', 'Stop all')),
                  ),
                ]),
              ]),
            ),
          ),
        ],

        if (failed.isNotEmpty) ...[
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: Icon(Icons.error_outline_rounded, color: t.colorScheme.error),
              title: Text(context.tr('${failed.length} échec(s)', '${failed.length} failed')),
              subtitle: Text(failed.values.first, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: TextButton(onPressed: service.retryFailedDownloads, child: Text(context.tr('Réessayer', 'Retry'))),
            ),
          ),
        ],

        SectionHeader(context.tr('Télécharger', 'Download')),
        if (online.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(context.tr('Tous tes sons sont déjà sur l\'appareil.', 'All your sounds are already on this device.'), style: muted),
          )
        else ...[
          ListTile(
            key: const ValueKey('download-all'),
            leading: const Icon(Icons.download_for_offline_rounded),
            title: Text(context.tr('Tout télécharger', 'Download all')),
            subtitle: Text(context.tr('${online.length} sons · ≈ ${formatBytes(service.estimateBytes(online))}', '${online.length} sounds · about ${formatBytes(service.estimateBytes(online))}')),
            onTap: () => confirmDownload(context, online),
          ),
          ListTile(
            leading: const Icon(Icons.linear_scale_rounded),
            title: Text(context.tr('Les plus récents…', 'Most recent…')),
            subtitle: Text(context.tr('Glisse pour choisir combien', 'Slide to choose how many')),
            onTap: () => _pickRecent(context, online),
          ),
          ListTile(
            key: const ValueKey('download-pick'),
            leading: const Icon(Icons.checklist_rounded),
            title: Text(context.tr('Choisir des sons…', 'Choose sounds…')),
            subtitle: Text(context.tr('Par nom ou par playlist', 'By name or playlist')),
            onTap: () => pushPage(context, const DownloadPickerScreen()),
          ),
        ],
      ]),
    );
  }

  Future<void> _pickRecent(BuildContext context, List<Track> online) async {
    final service = context.read<AccountsService>();
    final room = await deviceRoom(context.read<Library>());
    if (!context.mounted) return;
    final pick = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (sheet) => OfflineCountPicker(total: online.length, room: room, sizeOf: (n) => service.estimateBytes(online.take(n))),
    );
    if (pick != null && pick > 0 && context.mounted) await confirmDownload(context, online.take(pick).toList());
  }
}

/// Choix des sons à télécharger : recherche, playlist, tout cocher.
class DownloadPickerScreen extends StatefulWidget {
  const DownloadPickerScreen({super.key});

  @override
  State<DownloadPickerScreen> createState() => _DownloadPickerScreenState();
}

class _DownloadPickerScreenState extends State<DownloadPickerScreen> {
  final _selected = <int>{};
  String _query = '';
  int? _playlist;
  // Calculés une fois par état de la bibliothèque, pas à chaque son coché.
  List<Track>? _all;
  Set<int> _allIds = const {};
  List<Playlist> _playlists = const [];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final library = context.watch<Library>();
    final service = context.read<AccountsService>();
    final all = onlineOnly(library);
    if (!identical(all, _all)) {
      _all = all;
      _allIds = {for (final x in all) x.id};
      _playlists = library.playlists.where((p) => p.trackIds.any(_allIds.contains)).toList();
    }
    final allIds = _allIds;
    final playlists = _playlists;
    Iterable<Track> shown = all;
    if (_playlist != null) {
      final pl = library.playlist(_playlist!);
      shown = [for (final id in pl?.trackIds ?? const <int>[]) if (allIds.contains(id)) library.byId(id)!];
    }
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      shown = shown.where((x) => x.title.toLowerCase().contains(q) || x.displayArtist.toLowerCase().contains(q));
    }
    final list = shown.toList();
    _selected.removeWhere((id) => !allIds.contains(id)); // téléchargés entre-temps
    final chosen = [for (final x in all) if (_selected.contains(x.id)) x];
    final allShownSelected = list.isNotEmpty && list.every((x) => _selected.contains(x.id));

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Choisir des sons', 'Choose sounds')),
        actions: [
          TextButton(
            onPressed: list.isEmpty
                ? null
                : () => setState(() {
                      if (allShownSelected) {
                        _selected.removeAll(list.map((x) => x.id));
                      } else {
                        _selected.addAll(list.map((x) => x.id));
                      }
                    }),
            child: Text(allShownSelected ? context.tr('Aucun', 'None') : context.tr('Tout cocher', 'Select all')),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.tr('Rechercher un son', 'Search a sound'), isDense: true),
            onChanged: (v) => setState(() => _query = v.trim()),
          ),
        ),
        if (playlists.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(context.tr('Tous (${all.length})', 'All (${all.length})')), selected: _playlist == null, onSelected: (_) => setState(() => _playlist = null)),
              ),
              for (final pl in playlists)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(pl.name), selected: _playlist == pl.id, onSelected: (_) => setState(() => _playlist = pl.id)),
                ),
            ]),
          ),
        Expanded(
          child: list.isEmpty
              ? Center(child: Text(context.tr('Aucun son à télécharger ici', 'No sound to download here'), style: t.textTheme.bodyMedium))
              : ListView.builder(
                  itemCount: list.length,
                  itemExtent: 64,
                  itemBuilder: (context, i) {
                    final x = list[i];
                    final on = _selected.contains(x.id);
                    return ListTile(
                      leading: Artwork(artwork: x.artwork, size: 44, radius: FloRadius.xs, seed: x.album + x.title),
                      title: Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(x.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Checkbox(value: on, onChanged: (_) => setState(() => on ? _selected.remove(x.id) : _selected.add(x.id))),
                      onTap: () => setState(() => on ? _selected.remove(x.id) : _selected.add(x.id)),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('download-selected'),
                onPressed: chosen.isEmpty
                    ? null
                    : () async {
                        await confirmDownload(context, chosen);
                        if (context.mounted && service.cloudQueued > 0) Navigator.pop(context);
                      },
                icon: const Icon(Icons.download_rounded),
                label: Text(chosen.isEmpty
                    ? context.tr('Coche des sons', 'Tick some sounds')
                    : context.tr('Télécharger ${chosen.length} · ≈ ${formatBytes(service.estimateBytes(chosen))}',
                        'Download ${chosen.length} · about ${formatBytes(service.estimateBytes(chosen))}')),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
