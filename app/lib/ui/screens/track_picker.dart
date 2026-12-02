import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/models.dart';
import '../i18n.dart';
import '../widgets/common.dart';
import '../theme.dart';

/// Sélection multiple de titres à ajouter à une playlist (ouverte à sa création).
class TrackPickerScreen extends StatefulWidget {
  const TrackPickerScreen({super.key, required this.playlistId});
  final int playlistId;

  @override
  State<TrackPickerScreen> createState() => _TrackPickerScreenState();
}

class _TrackPickerScreenState extends State<TrackPickerScreen> {
  final _selected = <int>{};
  String _query = '';

  List<Track> _visible(Library library) {
    if (_query.trim().isEmpty) return library.tracks;
    final hits = library.search(_query).map((t) => t.id).toSet();
    return library.tracks.where((t) => hits.contains(t.id)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final pl = library.playlist(widget.playlistId);
    final already = pl?.trackIds.toSet() ?? const <int>{};
    final tracks = _visible(library);
    final selectable = tracks.where((t) => !already.contains(t.id)).toList();
    final allSelected = selectable.isNotEmpty && selectable.every((t) => _selected.contains(t.id));
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(pl == null ? context.tr('Ajouter des titres', 'Add tracks') : context.tr('Ajouter à « ${pl.name} »', 'Add to “${pl.name}”')),
        actions: [
          TextButton(
            onPressed: selectable.isEmpty
                ? null
                : () => setState(() {
                      if (allSelected) {
                        _selected.removeAll(selectable.map((t) => t.id));
                      } else {
                        _selected.addAll(selectable.map((t) => t.id));
                      }
                    }),
            child: Text(allSelected ? context.tr('Tout désélectionner', 'Deselect all') : context.tr('Tout sélectionner', 'Select all')),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SearchBar(
              hintText: context.tr('Rechercher un titre, un artiste…', 'Search a track, an artist…'),
              leading: const Icon(Icons.search_rounded),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
      ),
      body: tracks.isEmpty
          ? EmptyState(icon: Icons.search_off_rounded, title: context.tr('Aucun titre', 'No tracks'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 120),
              itemCount: tracks.length,
              itemBuilder: (context, i) {
                final t = tracks[i];
                final inside = already.contains(t.id);
                return CheckboxListTile(
                  value: inside || _selected.contains(t.id),
                  onChanged: inside
                      ? null
                      : (v) => setState(() => v == true ? _selected.add(t.id) : _selected.remove(t.id)),
                  secondary: Artwork(artwork: t.artwork, size: 44, radius: FloRadius.xs, seed: t.album + t.title),
                  title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(inside ? context.tr('Déjà dans la playlist', 'Already in playlist') : t.displayArtist, maxLines: 1),
                  controlAffinity: ListTileControlAffinity.trailing,
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: scheme.onSurface, foregroundColor: scheme.surface),
            onPressed: _selected.isEmpty
                ? null
                : () {
                    // Ordre de la bibliothèque, pas l'ordre des clics.
                    final ids = library.tracks.where((t) => _selected.contains(t.id)).map((t) => t.id).toList();
                    library.addToPlaylist(widget.playlistId, ids);
                    Navigator.pop(context, ids.length);
                  },
            icon: const Icon(Icons.playlist_add_rounded),
            label: Text(context.tr('Ajouter ${_selected.length} titre(s)', 'Add ${_selected.length} track(s)')),
          ),
        ),
      ),
    );
  }
}
