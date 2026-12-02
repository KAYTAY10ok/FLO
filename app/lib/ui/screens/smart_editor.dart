import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/smart_rules.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import 'detail_screens.dart';

String smartSortName(BuildContext context, SmartSort s) => switch (s) {
      SmartSort.title => context.tr('Titre', 'Title'),
      SmartSort.artist => context.tr('Artiste', 'Artist'),
      SmartSort.added => context.tr('Ajout le plus récent', 'Recently added'),
      SmartSort.plays => context.tr('Plus écoutés', 'Most played'),
      SmartSort.lastPlayed => context.tr('Écoutés récemment', 'Recently played'),
      SmartSort.duration => context.tr('Durée', 'Duration'),
      SmartSort.random => context.tr('Aléatoire', 'Random'),
    };

/// Création ou modification d'une liste intelligente, avec aperçu en direct.
class SmartPlaylistEditor extends StatefulWidget {
  const SmartPlaylistEditor({super.key, this.existing});
  final SmartPlaylist? existing;

  @override
  State<SmartPlaylistEditor> createState() => _SmartPlaylistEditorState();
}

class _SmartPlaylistEditorState extends State<SmartPlaylistEditor> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late SmartRules _r = widget.existing?.rules ?? const SmartRules();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  SmartRules _copy({
    Object? genre = _keep,
    Object? artist = _keep,
    bool? favoritesOnly,
    Object? minPlays = _keep,
    Object? maxPlays = _keep,
    Object? addedWithinDays = _keep,
    Object? notPlayedForDays = _keep,
    Object? minMinutes = _keep,
    Object? maxMinutes = _keep,
    SmartSort? sort,
    Object? limit = _keep,
  }) =>
      SmartRules(
        genre: genre == _keep ? _r.genre : genre as String?,
        artist: artist == _keep ? _r.artist : artist as String?,
        favoritesOnly: favoritesOnly ?? _r.favoritesOnly,
        minPlays: minPlays == _keep ? _r.minPlays : minPlays as int?,
        maxPlays: maxPlays == _keep ? _r.maxPlays : maxPlays as int?,
        addedWithinDays: addedWithinDays == _keep ? _r.addedWithinDays : addedWithinDays as int?,
        notPlayedForDays: notPlayedForDays == _keep ? _r.notPlayedForDays : notPlayedForDays as int?,
        minMinutes: minMinutes == _keep ? _r.minMinutes : minMinutes as int?,
        maxMinutes: maxMinutes == _keep ? _r.maxMinutes : maxMinutes as int?,
        sort: sort ?? _r.sort,
        limit: limit == _keep ? _r.limit : limit as int?,
      );

  void _set(SmartRules r) => setState(() => _r = r);

  void _save() {
    final library = context.read<Library>();
    final name = _name.text.trim().isEmpty ? context.tr('Liste intelligente', 'Smart playlist') : _name.text.trim();
    final e = widget.existing;
    if (e == null) {
      library.createSmartPlaylist(name, _r);
    } else {
      library.updateSmartPlaylist(e.id, name, _r);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final preview = library.evaluateSmart(_r);
    final genres = library.genres;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? context.tr('Nouvelle liste intelligente', 'New smart playlist') : context.tr('Modifier la liste', 'Edit playlist')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _save, child: Text(context.tr('Enregistrer', 'Save'))),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 140), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: TextField(
            key: const ValueKey('smart-name'),
            controller: _name,
            style: Theme.of(context).textTheme.headlineSmall,
            decoration: InputDecoration(hintText: context.tr('Nom de la liste', 'Playlist name'), border: InputBorder.none),
          ),
        ),
        SectionHeader(context.tr('Règles', 'Rules')),
        ListTile(
          title: Text(context.tr('Genre', 'Genre')),
          trailing: _Choice(
            child: DropdownButton<String?>(
            isExpanded: true,
            value: genres.contains(_r.genre) ? _r.genre : null,
            underline: const SizedBox(),
            hint: Text(context.tr('Tous', 'Any')),
            items: [
              DropdownMenuItem(value: null, child: Text(context.tr('Tous', 'Any'))),
              for (final g in genres) DropdownMenuItem(value: g, child: Text(g)),
            ],
            onChanged: (v) => _set(_copy(genre: v)),
          ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Autocomplete<String>(
            initialValue: TextEditingValue(text: _r.artist ?? ''),
            optionsBuilder: (v) => v.text.isEmpty
                ? const Iterable<String>.empty()
                : library.artistNames.where((a) => a.toLowerCase().contains(v.text.toLowerCase())).take(8),
            onSelected: (v) => _set(_copy(artist: v)),
            fieldViewBuilder: (context, controller, focus, submit) => TextField(
              key: const ValueKey('smart-artist'),
              controller: controller,
              focusNode: focus,
              decoration: InputDecoration(labelText: context.tr('Artiste contient', 'Artist contains')),
              onChanged: (v) => _set(_copy(artist: v.trim().isEmpty ? null : v.trim())),
            ),
          ),
        ),
        SwitchListTile(
          title: Text(context.tr('Favoris uniquement', 'Favorites only')),
          value: _r.favoritesOnly,
          onChanged: (v) => _set(_copy(favoritesOnly: v)),
        ),
        _NumberRule(
          label: context.tr('Écouté au moins (fois)', 'Played at least (times)'),
          value: _r.minPlays,
          onChanged: (v) => _set(_copy(minPlays: v)),
        ),
        _NumberRule(
          label: context.tr('Écouté au plus (fois)', 'Played at most (times)'),
          value: _r.maxPlays,
          onChanged: (v) => _set(_copy(maxPlays: v)),
        ),
        _NumberRule(
          label: context.tr('Ajouté depuis moins de (jours)', 'Added within (days)'),
          value: _r.addedWithinDays,
          onChanged: (v) => _set(_copy(addedWithinDays: v)),
        ),
        _NumberRule(
          label: context.tr('Pas écouté depuis (jours)', 'Not played for (days)'),
          value: _r.notPlayedForDays,
          onChanged: (v) => _set(_copy(notPlayedForDays: v)),
        ),
        _NumberRule(
          label: context.tr('Durée minimale (min)', 'Minimum length (min)'),
          value: _r.minMinutes,
          onChanged: (v) => _set(_copy(minMinutes: v)),
        ),
        _NumberRule(
          label: context.tr('Durée maximale (min)', 'Maximum length (min)'),
          value: _r.maxMinutes,
          onChanged: (v) => _set(_copy(maxMinutes: v)),
        ),
        SectionHeader(context.tr('Ordre et taille', 'Order and size')),
        ListTile(
          title: Text(context.tr('Trier par', 'Sort by')),
          trailing: _Choice(
            child: DropdownButton<SmartSort>(
              isExpanded: true,
              value: _r.sort,
              underline: const SizedBox(),
              items: [
                for (final s in SmartSort.values)
                  DropdownMenuItem(value: s, child: Text(smartSortName(context, s), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => _set(_copy(sort: v)),
            ),
          ),
        ),
        _NumberRule(
          label: context.tr('Nombre maximal de titres', 'Maximum number of tracks'),
          value: _r.limit,
          onChanged: (v) => _set(_copy(limit: v)),
        ),
        SectionHeader(context.tr('Aperçu : ${preview.length} titre(s)', 'Preview: ${preview.length} track(s)')),
        for (final t in preview.take(8))
          ListTile(
            dense: true,
            leading: Artwork(artwork: t.artwork, size: 36, radius: 6, seed: t.title),
            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(t.displayArtist, maxLines: 1),
          ),
        if (preview.length > 8)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text(context.tr('… et ${preview.length - 8} autre(s)', '… and ${preview.length - 8} more')),
          ),
      ]),
    );
  }
}

const _keep = Object();

/// Ligne « critère numérique » : vide = critère désactivé.
/// Liste déroulante à droite d'une ligne : largeur bornée (écrans étroits).
class _Choice extends StatelessWidget {
  const _Choice({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: (MediaQuery.sizeOf(context).width * 0.42).clamp(110.0, 220.0), child: child);
}

class _NumberRule extends StatefulWidget {
  const _NumberRule({required this.label, required this.value, required this.onChanged});
  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;
  @override
  State<_NumberRule> createState() => _NumberRuleState();
}

class _NumberRuleState extends State<_NumberRule> {
  late final _c = TextEditingController(text: widget.value?.toString() ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListTile(
        title: Text(widget.label),
        trailing: SizedBox(
          width: 72,
          child: TextField(
            controller: _c,
            textAlign: TextAlign.end,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(hintText: '—', isDense: true),
            onChanged: (v) => widget.onChanged(int.tryParse(v.trim())),
          ),
        ),
      );
}

void openCustomSmartPlaylist(BuildContext context, SmartPlaylist sp) => pushPage(
      context,
      TrackListScreen(
        title: sp.name,
        icon: Icons.auto_awesome_motion_rounded,
        tracksOf: (l) => l.evaluateSmart(l.customSmartPlaylist(sp.id)?.rules ?? sp.rules),
        emptyMessage: context.tr('Aucun titre ne correspond à ces règles.', 'No track matches these rules.'),
        appBarActions: [
          Builder(
            builder: (context) => IconButton(
              tooltip: context.tr('Modifier les règles', 'Edit rules'),
              icon: const Icon(Icons.tune_rounded),
              onPressed: () {
                final current = context.read<Library>().customSmartPlaylist(sp.id) ?? sp;
                pushPage(context, SmartPlaylistEditor(existing: current));
              },
            ),
          ),
          Builder(
            builder: (context) => IconButton(
              tooltip: context.tr('Supprimer', 'Delete'),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () {
                context.read<Library>().deleteSmartPlaylist(sp.id);
                Navigator.pop(context);
              },
            ),
          ),
        ],
      ),
    );
