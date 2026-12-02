import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/models.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/track_tile.dart';
import 'detail_screens.dart';
import '../theme.dart';

/// Recherche unifiée (E3) : plein texte, sans accents, pendant la frappe.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.focus});
  final FocusNode? focus;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _genre;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () => setState(() => _query = v.trim()));
  }

  void _commit() => context.read<Library>().addSearch(_query);

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    var tracks = _query.isEmpty ? <Track>[] : library.search(_query);
    if (_genre != null) tracks = (_query.isEmpty ? library.tracks : tracks).where((t) => t.genre == _genre).toList();
    final q = _query.toLowerCase();
    final albums = q.isEmpty ? <Album>[] : library.albums.where((a) => a.title.toLowerCase().contains(q) || a.artist.toLowerCase().contains(q)).take(10).toList();
    final artists = q.isEmpty ? <Artist>[] : library.artists.where((a) => a.name.toLowerCase().contains(q)).take(10).toList();
    final playlists = q.isEmpty ? <Playlist>[] : library.playlists.where((p) => p.name.toLowerCase().contains(q)).toList();
    final nothing = tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Recherche', 'Search'), style: Theme.of(context).textTheme.headlineMedium),
        centerTitle: false,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              controller: _controller,
              focusNode: widget.focus,
              hintText: context.tr('Titres, artistes, albums, genres…', 'Tracks, artists, albums, genres…'),
              leading: const Icon(Icons.search_rounded),
              trailing: [
                if (_controller.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _query = '');
                    },
                  ),
              ],
              onChanged: _onChanged,
              onSubmitted: (_) => _commit(),
              elevation: const WidgetStatePropertyAll(0),
            ),
          ),
        ),
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 140), children: [
        if (library.genres.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final g in library.genres.take(15))
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(label: Text(g), selected: _genre == g, onSelected: (v) => setState(() => _genre = v ? g : null)),
                ),
            ]),
          ),
        if (_query.isEmpty && _genre == null) ...[
          if (library.recentSearches.isNotEmpty) ...[
            SectionHeader(context.tr('Recherches récentes', 'Recent searches'), action: context.tr('Effacer', 'Clear'), onAction: library.clearSearches),
            for (final s in library.recentSearches)
              ListTile(
                leading: const Icon(Icons.history_rounded),
                title: Text(s),
                onTap: () {
                  _controller.text = s;
                  setState(() => _query = s);
                },
              ),
          ] else
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(context.tr('Tout est disponible hors ligne : la recherche fonctionne en mode avion.', 'Everything is available offline: search works in airplane mode.'),
                  textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
        ] else if (nothing)
          EmptyState(icon: Icons.search_off_rounded, title: context.tr('Aucun résultat', 'No results'), message: '« $_query »')
        else ...[
          if (artists.isNotEmpty) ...[
            SectionHeader(context.tr('Artistes', 'Artists')),
            for (final a in artists)
              ListTile(
                leading: Artwork(artwork: a.artwork, size: 48, radius: 24, seed: a.name, icon: Icons.person_rounded),
                title: Text(a.name),
                onTap: () {
                  _commit();
                  pushPage(context, ArtistScreen(name: a.name));
                },
              ),
          ],
          if (albums.isNotEmpty) ...[
            SectionHeader('Albums'),
            for (final a in albums)
              ListTile(
                leading: Artwork(artwork: a.artwork, size: 48, radius: FloRadius.xs, seed: a.title),
                title: Text(a.title),
                subtitle: Text(a.artist),
                onTap: () {
                  _commit();
                  pushPage(context, AlbumScreen(albumKey: a.key));
                },
              ),
          ],
          if (playlists.isNotEmpty) ...[
            const SectionHeader('Playlists'),
            for (final p in playlists)
              ListTile(leading: const Icon(Icons.queue_music_rounded), title: Text(p.name), onTap: () => pushPage(context, PlaylistScreen(id: p.id))),
          ],
          if (tracks.isNotEmpty) ...[
            SectionHeader(context.tr('Titres', 'Tracks')),
            for (var i = 0; i < tracks.length; i++)
              TrackTile(
                track: tracks[i],
                context_: tracks,
                index: i,
                onTap: () {
                  _commit();
                  context.read<PlayerController>().playTrack(tracks[i], context: tracks);
                },
              ),
          ],
        ],
      ]),
    );
  }
}
