import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/accounts_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';

import '../../analysis/analysis_service.dart';
import '../../core/library.dart';
import '../../core/models.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../screens/detail_screens.dart';
import 'common.dart';
import '../theme.dart';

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
    final available = library.isCloud(track) || library.fileExists(track);
    if (library.needsDetails(track)) {
      // Son TikTok incomplet (export) : détails demandés quand il s'affiche.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.read<AccountsService>().wantDetails([track], first: true);
      });
    }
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
                Artwork(artwork: track.artwork, size: 48, radius: FloRadius.xs, seed: track.album + track.title),
                if (isCurrent)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(FloRadius.xs)),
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
            ] else if (library.isCloud(track)) ...[
              // Son en ligne (pas encore téléchargé) ; téléchargement en cours.
              _CloudBadge(trackId: track.id),
              const SizedBox(width: 4),
            ],
            if (available && track.favorite) ...[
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
              // « … » toujours visible (aussi sur iPhone) : menu du titre.
              IconButton(
                tooltip: context.tr('Plus d\'options', 'More options'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.more_horiz_rounded),
                onPressed: () => showTrackMenu(context, track, playlistId: playlistId, playlistIndex: index),
              ),
            ]),
      ),
    );
  }
}

/// Ouvre un lien dans son app (TikTok, YouTube) ou le navigateur.
Future<void> openExternal(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) showSnack(context, context.tr('Impossible d\'ouvrir le lien', 'Couldn\'t open the link'));
}

/// Menu d'actions d'un titre (feuille en bas sur mobile, menu contextuel sur ordinateur).
Future<void> showTrackMenu(BuildContext context, Track track, {Offset? position, int? playlistId, int? playlistIndex}) async {
  final player = context.read<PlayerController>();
  final library = context.read<Library>();
  final fresh = library.byId(track.id) ?? track;
  final cloud = library.isCloud(fresh);
  final soundPage = library.soundPageOf(fresh.id);
  final origin = library.originOf(fresh.id);
  final actions = <(IconData, String, VoidCallback)>[
    // Son en ligne : télécharger pour l'écoute hors ligne, en premier.
    if (cloud)
      (Icons.download_for_offline_rounded, context.tr('Télécharger (hors ligne)', 'Download (offline)'), () {
        context.read<AccountsService>().downloadSounds([fresh]);
        showSnack(context, context.tr('Téléchargement de « ${fresh.title} »…', 'Downloading “${fresh.title}”…'));
      }),
    // D'où vient le son, téléchargé ou non : le son et la vidéo sur TikTok.
    if (soundPage != null)
      (Icons.graphic_eq_rounded, context.tr('Ouvrir le son dans TikTok', 'Open sound in TikTok'), () => openExternal(context, soundPage)),
    if (origin != null)
      (Icons.smart_display_rounded, context.tr('Vidéo d\'origine', 'Original video'), () => openExternal(context, origin)),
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
    (Icons.ios_share_rounded, context.tr('Partager', 'Share'), () => shareTracks(context, [fresh])),
    (Icons.info_outline_rounded, context.tr('Informations et modifier', 'Info and edit'), () => showTrackInfo(context, fresh)),
    (Icons.playlist_remove_rounded, context.tr('Retirer de la bibliothèque', 'Remove from library'), () => confirmRemove(context, [fresh])),
    if (!cloud) (Icons.delete_forever_rounded, context.tr('Supprimer le fichier', 'Delete file'), () => confirmDeleteFiles(context, [fresh])),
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
            leading: Artwork(artwork: fresh.artwork, size: 48, radius: FloRadius.xs, seed: fresh.album + fresh.title),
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
              Builder(builder: (context) {
                final service = context.watch<AnalysisService>();
                final a = service.of(t.id);
                if (a == null) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: service.failed(t.id) ? null : () => service.prioritize([t.id]),
                      icon: const Icon(Icons.graphic_eq_rounded, size: 18),
                      label: Text(service.failed(t.id)
                          ? context.tr('Analyse impossible pour ce fichier', 'This file could not be analyzed')
                          : service.current == t.id
                              ? context.tr('Analyse en cours…', 'Analyzing…')
                              : context.tr('Analyser le tempo et la tonalité', 'Analyze tempo and key')),
                    ),
                  );
                }
                return Column(children: [
                  _info(context, context.tr('Tempo', 'Tempo'), '${a.bpm.toStringAsFixed(1)} BPM${a.bpmConfidence < 0.2 ? context.tr(' (incertain)', ' (uncertain)') : ''}'),
                  _info(context, context.tr('Tonalité', 'Key'), '${a.keyName} · ${a.camelot}'),
                  _info(context, context.tr('Énergie', 'Energy'), '${(a.energy * 100).round()} %'),
                  _info(context, 'Intro / outro', '${formatDuration(a.introEnd)} · ${formatDuration(a.outroStart)}'),
                ]);
              }),
              _info(context, context.tr('Écoutes', 'Plays'), '${t.playCount}'),
              _info(context, context.tr('Ajouté le', 'Added'), MaterialLocalizations.of(context).formatMediumDate(t.addedAt)),
              _info(context, context.tr('Disponibilité', 'Availability'),
                  library.isCloud(t)
                      ? context.tr('En ligne (TikTok)', 'Online (TikTok)')
                      : library.fileExists(t)
                          ? context.tr('Local', 'Local')
                          : context.tr('Fichier introuvable', 'File missing')),
              _info(context, context.tr('Emplacement', 'Location'), library.isCloud(t) ? (library.cloudOf(t.id)?.pageUrl ?? '') : library.paths.resolve(t.path)),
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

/// Partage : fichier audio (envoyer à quelqu'un, AirDrop…) ou simple texte.
Future<void> shareTracks(BuildContext context, List<Track> tracks, {Rect? origin}) async {
  final library = context.read<Library>();
  final text = tracks.map((t) => t.displayArtist.isEmpty ? t.title : '${t.title} — ${t.displayArtist}').join('\n');
  final box = context.findRenderObject() as RenderBox?;
  final where = origin ?? (box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null);
  final choice = await showModalBottomSheet<int>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.audio_file_rounded),
          title: Text(context.tr('Partager le fichier audio', 'Share the audio file')),
          subtitle: Text(context.tr('AirDrop, Messages, e-mail…', 'AirDrop, Messages, e-mail…')),
          onTap: () => Navigator.pop(sheet, 0),
        ),
        ListTile(
          leading: const Icon(Icons.short_text_rounded),
          title: Text(context.tr('Partager le titre et l\'artiste', 'Share title and artist')),
          subtitle: Text(text.split('\n').first, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.pop(sheet, 1),
        ),
      ]),
    ),
  );
  if (choice == null) return;
  try {
    if (choice == 0) {
      final files = [
        for (final t in tracks)
          if (library.fileExists(t)) XFile(library.paths.resolve(t.path)),
      ];
      if (files.isEmpty) {
        // Sons en ligne : on partage le lien TikTok du son.
        final links = [for (final t in tracks) ?library.cloudOf(t.id)?.pageUrl];
        if (links.isNotEmpty) {
          await SharePlus.instance.share(ShareParams(text: [text, ...links].join('\n'), sharePositionOrigin: where));
          return;
        }
        if (context.mounted) showSnack(context, context.tr('Fichier introuvable', 'File not found'));
        return;
      }
      await SharePlus.instance.share(ShareParams(files: files, text: text, sharePositionOrigin: where));
    } else {
      await SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: where));
    }
  } catch (e) {
    if (context.mounted) showSnack(context, '$e');
  }
}

/// Suppression réelle des fichiers de l'appareil, après confirmation.
Future<void> confirmDeleteFiles(BuildContext context, List<Track> tracks) async {
  final library = context.read<Library>();
  final size = tracks.fold<int>(0, (a, t) => a + t.fileSize);
  final outside = tracks.where((t) => !t.ownedCopy && !t.path.startsWith('doc:')).length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      icon: Icon(Icons.delete_forever_rounded, color: Theme.of(d).colorScheme.error),
      title: Text(tracks.length == 1
          ? context.tr('Supprimer « ${tracks.first.title} » ?', 'Delete “${tracks.first.title}”?')
          : context.tr('Supprimer ${tracks.length} fichiers ?', 'Delete ${tracks.length} files?')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('Le fichier est effacé de l\'appareil et libère ${formatBytes(size)}. Cette action est définitive.',
            'The file is erased from the device, freeing ${formatBytes(size)}. This cannot be undone.')),
        if (outside > 0) ...[
          const SizedBox(height: 8),
          Text(
            context.tr('Attention : $outside fichier(s) se trouvent hors de FLŌ (dossier suivi) et seront aussi effacés de ce dossier.',
                'Warning: $outside file(s) live outside FLŌ (watched folder) and will be erased there too.'),
            style: TextStyle(color: Theme.of(d).colorScheme.error),
          ),
        ],
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error, foregroundColor: Theme.of(d).colorScheme.onError),
          onPressed: () => Navigator.pop(d, true),
          child: Text(context.tr('Supprimer', 'Delete')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final failures = library.deleteFiles(tracks);
  if (!context.mounted) return;
  showSnack(
    context,
    failures.isEmpty
        ? context.tr('${formatBytes(size)} libérés', '${formatBytes(size)} freed')
        : context.tr('${failures.length} fichier(s) non supprimé(s) : ${failures.first}', '${failures.length} file(s) not deleted: ${failures.first}'),
  );
}

/// Petit nuage : son en ligne ; roue : téléchargement en cours ; alerte : échec.
class _CloudBadge extends StatelessWidget {
  const _CloudBadge({required this.trackId});
  final int trackId;

  @override
  Widget build(BuildContext context) {
    final state = context.select<AccountsService, String?>((a) => a.cloudDownloads[trackId]);
    final scheme = Theme.of(context).colorScheme;
    if (state == 'queued' || state == 'running') {
      return SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: scheme.primary));
    }
    if (state != null && state.startsWith('failed:')) {
      return Tooltip(message: state.substring(7), child: Icon(Icons.error_outline_rounded, size: 14, color: scheme.error));
    }
    return Icon(Icons.cloud_outlined, size: 14, color: scheme.onSurfaceVariant);
  }
}
