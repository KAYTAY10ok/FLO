import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/models.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../screens/detail_screens.dart';
import 'common.dart';

/// Ligne de titre : appui = lecture dans son contexte, menu = actions.
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.context_,
    this.index,
    this.showArtwork = true,
    this.trailing,
    this.onTap,
    this.playlistId,
  });

  final Track track;

  /// Liste dans laquelle le titre est joué (album, playlist, résultats…).
  final List<Track> context_;
  final int? index;
  final bool showArtwork;
  final Widget? trailing;
  final VoidCallback? onTap;
  final int? playlistId;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final isCurrent = context.select<PlayerController, bool>((p) => p.current?.id == track.id);
    final scheme = Theme.of(context).colorScheme;
    final library = context.read<Library>();
    final available = library.fileExists(track);
    final variants = library.variantsOf(track.id).length;
    final subtitle = [
      if (track.displayArtist.isNotEmpty) track.displayArtist,
      if (track.album.isNotEmpty && showArtwork) track.album,
    ].join(' · ');
    return GestureDetector(
      onSecondaryTapUp: (d) => showTrackMenu(context, track, position: d.globalPosition, playlistId: playlistId, playlistIndex: index),
      child: ListTile(
        onTap: onTap ?? () => player.playTrack(track, context: context_),
        onLongPress: () => showTrackMenu(context, track, playlistId: playlistId, playlistIndex: index),
        leading: showArtwork
            ? Stack(children: [
                Artwork(artwork: track.artwork, size: 48, radius: 8, seed: track.album + track.title),
                if (isCurrent)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.graphic_eq_rounded, color: Colors.white),
                    ),
                  ),
              ])
            : SizedBox(
                width: 28,
                child: isCurrent
                    ? Icon(Icons.graphic_eq_rounded, color: scheme.primary)
                    : Text('${track.trackNumber ?? (index ?? 0) + 1}',
                        textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
              ),
        title: Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: !available ? scheme.onSurface.withValues(alpha: 0.4) : (isCurrent ? scheme.primary : null),
            fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        subtitle: Row(
          children: [
            if (!available) ...[
              Icon(Icons.link_off_rounded, size: 14, color: scheme.error),
              const SizedBox(width: 4),
            ] else if (track.favorite) ...[
              Icon(Icons.favorite_rounded, size: 13, color: scheme.primary),
              const SizedBox(width: 4),
            ],
            if (variants > 0) ...[
              Icon(Icons.layers_rounded, size: 13, color: scheme.onSurfaceVariant),
              Text(' ${variants + 1}  ', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
            Expanded(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
        trailing: trailing ??
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (track.durationMs > 0)
                Text(formatDuration(track.duration), style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
              // Sur iPhone : appui long pour le menu, l'écran reste épuré.
              if (isDesktopLayout(context))
                IconButton(
                  tooltip: context.tr('Plus d\'options', 'More options'),
                  icon: const Icon(Icons.more_horiz_rounded),
                  onPressed: () => showTrackMenu(context, track, playlistId: playlistId, playlistIndex: index),
                )
              else
                const SizedBox(width: 12),
            ]),
      ),
    );
  }
}

/// Menu d'actions d'un titre (feuille en bas sur mobile, menu contextuel sur ordinateur).
Future<void> showTrackMenu(BuildContext context, Track track, {Offset? position, int? playlistId, int? playlistIndex}) async {
  final player = context.read<PlayerController>();
  final library = context.read<Library>();
  final fresh = library.byId(track.id) ?? track;
  final actions = <(IconData, String, VoidCallback)>[
    (Icons.playlist_play_rounded, context.tr('Lire ensuite', 'Play next'), () {
      player.playNext([fresh]);
      showSnack(context, context.tr('Lu ensuite', 'Playing next'));
    }),
    (Icons.queue_music_rounded, context.tr('Ajouter à la file', 'Add to queue'), () {
      player.addToQueue([fresh]);
      showSnack(context, context.tr('Ajouté à la file d\'attente', 'Added to queue'));
    }),
    (Icons.playlist_add_rounded, context.tr('Ajouter à une playlist…', 'Add to playlist…'), () => addToPlaylistDialog(context, [fresh])),
    (
      fresh.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      fresh.favorite ? context.tr('Retirer des favoris', 'Remove from favorites') : context.tr('Ajouter aux favoris', 'Add to favorites'),
      () => library.toggleFavorite(fresh)
    ),
    if (fresh.album.isNotEmpty)
      (Icons.album_rounded, context.tr('Aller à l\'album', 'Go to album'), () {
        final a = library.albumOf(fresh);
        if (a != null) pushPage(context, AlbumScreen(albumKey: a.key));
      }),
    if (fresh.displayArtist.isNotEmpty)
      (Icons.person_rounded, context.tr('Aller à l\'artiste', 'Go to artist'), () => pushPage(context, ArtistScreen(name: fresh.displayArtist))),
    if (playlistId != null && playlistIndex != null)
      (Icons.playlist_remove_rounded, context.tr('Retirer de la playlist', 'Remove from playlist'), () {
        final pl = library.playlist(playlistId);
        if (pl == null) return;
        final ids = List.of(pl.trackIds)..removeAt(playlistIndex);
        library.setPlaylistTracks(playlistId, ids);
      }),
    (Icons.info_outline_rounded, context.tr('Informations et modifier', 'Info and edit'), () => showTrackInfo(context, fresh)),
    (Icons.delete_outline_rounded, context.tr('Retirer de la bibliothèque', 'Remove from library'), () => confirmRemove(context, [fresh])),
  ];

  if (position != null) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final selected = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        for (var i = 0; i < actions.length; i++)
          PopupMenuItem(value: i, child: Row(children: [Icon(actions[i].$1, size: 20), const SizedBox(width: 12), Text(actions[i].$2)])),
      ],
    );
    if (selected != null && context.mounted) actions[selected].$3();
    return;
  }

  final selected = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    useRootNavigator: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Artwork(artwork: fresh.artwork, size: 48, radius: 8, seed: fresh.album + fresh.title),
            title: Text(fresh.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(fresh.displayArtist, maxLines: 1),
          ),
          const Divider(),
          for (var i = 0; i < actions.length; i++)
            ListTile(leading: Icon(actions[i].$1), title: Text(actions[i].$2), onTap: () => Navigator.pop(sheet, i)),
        ]),
      ),
    ),
  );
  if (selected != null && context.mounted) actions[selected].$3();
}

Future<void> addToPlaylistDialog(BuildContext context, List<Track> tracks) async {
  final library = context.read<Library>();
  final newLabel = context.tr('Nouvelle playlist…', 'New playlist…');
  final chosen = await showDialog<int>(
    context: context,
    builder: (d) => SimpleDialog(
      title: Text(context.tr('Ajouter à une playlist', 'Add to playlist')),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(d, -1),
          child: Row(children: [const Icon(Icons.add_rounded), const SizedBox(width: 12), Text(newLabel)]),
        ),
        for (final p in library.playlists)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(d, p.id),
            child: Row(children: [const Icon(Icons.queue_music_rounded), const SizedBox(width: 12), Expanded(child: Text(p.name))]),
          ),
      ],
    ),
  );
  if (chosen == null || !context.mounted) return;
  final ids = tracks.map((t) => t.id).toList();
  if (chosen == -1) {
    final name = await promptText(context,
        title: context.tr('Nouvelle playlist', 'New playlist'), hint: context.tr('Nom', 'Name'), ok: context.tr('Créer', 'Create'));
    if (name == null || name.isEmpty) return;
    library.createPlaylist(name, ids);
  } else {
    library.addToPlaylist(chosen, ids);
  }
  if (context.mounted) showSnack(context, context.tr('Ajouté à la playlist', 'Added to playlist'));
}

Future<void> confirmRemove(BuildContext context, List<Track> tracks) async {
  final library = context.read<Library>();
  final owned = tracks.any((t) => t.ownedCopy);
  var deleteCopy = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setState) => AlertDialog(
        title: Text(context.tr('Retirer de la bibliothèque ?', 'Remove from library?')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr(
              'Les fichiers originaux ne sont pas supprimés. Les favoris et l\'historique de ces titres seront perdus.',
              'Original files are not deleted. Favorites and history for these tracks will be lost.')),
          if (owned)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: deleteCopy,
              onChanged: (v) => setState(() => deleteCopy = v ?? false),
              title: Text(context.tr('Supprimer aussi la copie stockée par FLŌ', 'Also delete the copy stored by FLŌ')),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Retirer', 'Remove'))),
        ],
      ),
    ),
  );
  if (ok == true) library.remove(tracks, deleteOwnedCopy: deleteCopy);
}

Future<void> showTrackInfo(BuildContext context, Track t) async {
  final library = context.read<Library>();
  final title = TextEditingController(text: t.title);
  final artist = TextEditingController(text: t.artist);
  final album = TextEditingController(text: t.album);
  final genre = TextEditingController(text: t.genre);
  final variants = library.variantsOf(t.id);
  final save = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, setState) {
      final ref = library.byId(t.id) ?? t;
      return AlertDialog(
        title: Text(context.tr('Informations', 'Info')),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: title, decoration: InputDecoration(labelText: context.tr('Titre', 'Title'))),
              TextField(controller: artist, decoration: InputDecoration(labelText: context.tr('Artiste', 'Artist'))),
              TextField(controller: album, decoration: InputDecoration(labelText: 'Album')),
              TextField(controller: genre, decoration: InputDecoration(labelText: context.tr('Genre', 'Genre'))),
              const SizedBox(height: 16),
              _info(context, context.tr('Format', 'Format'),
                  [t.format.toUpperCase(), if (t.bitrate != null) '${t.bitrate! ~/ 1000} kb/s', if (t.sampleRate != null) '${t.sampleRate} Hz'].join(' · ')),
              _info(context, context.tr('Taille', 'Size'), formatBytes(t.fileSize)),
              _info(context, context.tr('Durée', 'Duration'), formatDuration(t.duration)),
              _info(context, context.tr('Écoutes', 'Plays'), '${t.playCount}'),
              _info(context, context.tr('Ajouté le', 'Added'), MaterialLocalizations.of(context).formatMediumDate(t.addedAt)),
              _info(context, context.tr('Disponibilité', 'Availability'),
                  library.fileExists(t) ? context.tr('Local', 'Local') : context.tr('Fichier introuvable', 'File missing')),
              _info(context, context.tr('Emplacement', 'Location'), library.paths.resolve(t.path)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Exclure d\'AutoRemix', 'Exclude from AutoRemix')),
                subtitle: Text(context.tr('Jamais de fondu sur ce titre', 'Never crossfade this track')),
                value: ref.excludedFromRemix,
                onChanged: (v) {
                  library.setExcludedFromRemix(ref, v);
                  setState(() {});
                },
              ),
              if (variants.isNotEmpty) ...[
                const Divider(),
                Text(context.tr('Autres versions regroupées', 'Other grouped versions'), style: Theme.of(context).textTheme.titleSmall),
                for (final v in variants)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(v.title),
                    subtitle: Text('${v.format.toUpperCase()} · ${formatDuration(v.duration)}'),
                    trailing: Wrap(children: [
                      IconButton(
                        tooltip: context.tr('Utiliser cette version', 'Use this version'),
                        icon: const Icon(Icons.star_outline_rounded),
                        onPressed: () {
                          library.makePreferred(v);
                          Navigator.pop(d, false);
                        },
                      ),
                      IconButton(
                        tooltip: context.tr('Séparer', 'Ungroup'),
                        icon: const Icon(Icons.call_split_rounded),
                        onPressed: () {
                          library.ungroup(v);
                          Navigator.pop(d, false);
                        },
                      ),
                    ]),
                  ),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Fermer', 'Close'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Enregistrer', 'Save'))),
        ],
      );
    }),
  );
  if (save == true) {
    library.editInfo(t, title: title.text.trim().isEmpty ? t.title : title.text.trim(), artist: artist.text.trim(), album: album.text.trim(), genre: genre.text.trim());
  }
}

Widget _info(BuildContext context, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 110, child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
        Expanded(child: SelectableText(value)),
      ]),
    );
