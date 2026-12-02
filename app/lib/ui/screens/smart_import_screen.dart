import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/importer.dart';
import '../../core/library.dart';
import '../../core/models.dart';
import '../../core/smart_import.dart';
import '../../core/social_export.dart';
import '../../platform/iphone_music.dart';
import '../../player/player_controller.dart';
import '../../core/accounts_service.dart';
import '../link_actions.dart';
import '../theme.dart';
import '../widgets/track_tile.dart';
import '../i18n.dart';
import '../import_actions.dart';
import '../widgets/common.dart';

/// Smart Import (cahier p. 7), version légale :
/// - export officiel TikTok / Instagram → les N favoris les plus récents ;
/// - liens partagés ou collés → liste « À trouver » ;
/// - vidéo enregistrée avec le bouton officiel de l'app → son importé.
class SmartImportScreen extends StatefulWidget {
  const SmartImportScreen({super.key});

  @override
  State<SmartImportScreen> createState() => _SmartImportScreenState();
}

class _SmartImportScreenState extends State<SmartImportScreen> {
  bool _converting = false;

  @override
  void initState() {
    super.initState();
    // Anciens liens TikTok « à trouver » : convertis en sons jouables.
    WidgetsBinding.instance.addPostFrameCallback((_) => _convert());
  }

  Future<void> _convert() async {
    final service = context.read<AccountsService>();
    final pending = context.read<Library>().finds.where((f) => !f.found && detectPlatform(f.url) == SocialPlatform.tiktok);
    if (service.tiktok == null || pending.isEmpty || _converting) return;
    setState(() => _converting = true);
    try {
      await service.resolveTikTokFinds();
    } finally {
      if (mounted) setState(() => _converting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final finds = library.finds;
    final pending = finds.where((f) => !f.found).toList();
    final done = finds.where((f) => f.found).toList();
    // Sons ajoutés par lien (sans compte), du plus récent au plus ancien.
    final linked = library.allTracks.where((t) => library.isCloud(t) || library.cloudOf(t.id) != null).where((t) => library.cloudOf(t.id)?.accountId == null).toList()
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Liens et vidéos', 'Links and videos'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 140), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => addLinksFlow(context),
            icon: const Icon(Icons.content_paste_rounded),
            label: Text(context.tr('Coller un lien', 'Paste a link')),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Text(
            context.tr(
                'TikTok : copie le lien d\'une vidéo ou d\'un son (Partager › Copier le lien), puis colle-le ici : le son arrive dans ta bibliothèque avec son nom et son image, prêt à écouter ou à télécharger. YouTube et Instagram : le lien est gardé dans « À trouver ».',
                'TikTok: copy a video or sound link (Share › Copy link), then paste it here: the sound lands in your library with its name and image, ready to play or download. YouTube and Instagram: the link is kept in “To find”.'),
            style: t.textTheme.bodySmall,
          ),
        ),
        if (linked.isNotEmpty) ...[
          SectionHeader(context.tr('Sons ajoutés par lien (${linked.length})', 'Sounds added by link (${linked.length})'),
              action: context.tr('Tout écouter', 'Play all'), onAction: () => context.read<PlayerController>().playTracks(linked)),
          for (final (i, tr) in linked.indexed) TrackTile(track: tr, context_: linked, index: i),
        ],
        SectionHeader(context.tr('Autres sources', 'Other sources')),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            _ActionCard(
              icon: Icons.archive_outlined,
              title: context.tr('Export TikTok / Instagram', 'TikTok / Instagram export'),
              subtitle: context.tr('Sons favoris et liens, depuis l\'export de tes données', 'Favorite sounds and links, from your data export'),
              onTap: () => importSocialExport(context),
            ),
            if (IphoneMusic.available)
              _ActionCard(
                icon: Icons.library_music_outlined,
                title: context.tr('Vérifier dans Musique', 'Check in Music'),
                subtitle: context.tr('Déjà sur Apple Music ? Pas de doublon', 'Already on Apple Music? No duplicate'),
                onTap: () => matchWithIphoneMusic(context),
              ),
            _ActionCard(
              icon: Icons.video_library_outlined,
              title: context.tr('Son d\'une vidéo enregistrée', 'Audio from a saved video'),
              subtitle: context.tr('Garde seulement la musique', 'Keeps only the music'),
              onTap: () => importSavedVideos(context),
            ),
          ]),
        ),
        SectionHeader(context.tr('À trouver (${pending.length})', 'To find (${pending.length})')),
        if (_converting)
          ListTile(
            leading: const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            title: Text(context.tr('Conversion des liens TikTok en sons…', 'Turning TikTok links into sounds…')),
          ),
        if (pending.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text(context.tr('Aucun lien en attente.', 'No pending link.'), style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
          ),
        for (final f in pending) _FindTile(find: f),
        if (done.isNotEmpty) ...[
          SectionHeader(context.tr('Trouvés (${done.length})', 'Found (${done.length})')),
          for (final f in done) _FindTile(find: f),
        ],
      ]),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return SizedBox(
      width: w >= 840 ? 260 : (w - 42) / 2,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 26),
              const SizedBox(height: 10),
              Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      ),
    );
  }
}

IconData platformIcon(SocialPlatform p) => switch (p) {
      SocialPlatform.tiktok => Icons.music_video_rounded,
      SocialPlatform.instagram => Icons.camera_alt_outlined,
      SocialPlatform.youtube => Icons.smart_display_outlined,
      SocialPlatform.soundcloud => Icons.cloud_outlined,
      SocialPlatform.spotify => Icons.graphic_eq_rounded,
      SocialPlatform.appleMusic => Icons.music_note_rounded,
      SocialPlatform.other => Icons.link_rounded,
    };

String platformName(SocialPlatform p) => switch (p) {
      SocialPlatform.tiktok => 'TikTok',
      SocialPlatform.instagram => 'Instagram',
      SocialPlatform.youtube => 'YouTube',
      SocialPlatform.soundcloud => 'SoundCloud',
      SocialPlatform.spotify => 'Spotify',
      SocialPlatform.appleMusic => 'Apple Music',
      SocialPlatform.other => 'Web',
    };

String kindName(BuildContext context, FindKind k) => switch (k) {
      FindKind.like => context.tr('J\'aime', 'Liked'),
      FindKind.favorite => context.tr('Favori', 'Favorite'),
      FindKind.sound => context.tr('Son favori', 'Favorite sound'),
      FindKind.saved => context.tr('Enregistré', 'Saved'),
      FindKind.shared => context.tr('Partagé', 'Shared'),
    };

class _FindTile extends StatelessWidget {
  const _FindTile({required this.find});
  final Find find;

  @override
  Widget build(BuildContext context) {
    final library = context.read<Library>();
    final platform = detectPlatform(find.url);
    final track = find.trackId == null ? null : library.byId(find.trackId!);
    final date = find.savedAt ?? find.addedAt;
    final inAppleMusic = track == null && find.external != null;
    final service = context.watch<AccountsService>();
    final tiktok = platform == SocialPlatform.tiktok;
    return ListTile(
      leading: track != null
          ? Artwork(artwork: track.artwork, size: 48, radius: FloRadius.xs, seed: track.title)
          : ClipRRect(
              borderRadius: BorderRadius.circular(FloRadius.xs),
              child: SizedBox.square(
                dimension: 48,
                child: find.thumbnail == null
                    ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHigh, child: Icon(platformIcon(platform), size: 22))
                    : Image.network(find.thumbnail!, fit: BoxFit.cover, errorBuilder: (_, _, _) => Icon(platformIcon(platform))),
              ),
            ),
      title: Text(
        track?.title ?? find.externalLabel ?? find.title ?? find.caption ?? context.tr('Vidéo ${platformName(platform)}', '${platformName(platform)} video'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: find.caption != null && track == null && !inAppleMusic,
      subtitle: Text(
        [
          platformName(platform),
          kindName(context, find.kind),
          MaterialLocalizations.of(context).formatShortDate(date),
          if (track != null) track.displayArtist,
          if (inAppleMusic) context.tr('dans Apple Music', 'in Apple Music'),
          if (find.downloadError != null) find.downloadError!,
        ].join(' · ') +
            (find.caption != null && track == null && !inAppleMusic ? '\n« ${find.caption} »${find.author != null ? ' — ${find.author}' : ''}' : ''),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: track != null
          ? IconButton(
              tooltip: context.tr('Écouter', 'Play'),
              icon: const Icon(Icons.play_circle_outline_rounded),
              onPressed: () => context.read<PlayerController>().playTrack(track),
            )
          : inAppleMusic
              ? IconButton(
                  tooltip: context.tr('Écouter dans Musique', 'Play in Music'),
                  icon: const Icon(Icons.play_circle_outline_rounded),
                  onPressed: () async {
                    await IphoneMusic.playInMusicApp([find.externalId!]);
                    if (context.mounted) await context.read<PlayerController>().pause();
                  },
                )
              : tiktok && service.tiktok != null
                  // TikTok pas encore converti : réessayer d'en faire un son jouable.
                  ? IconButton(
                      tooltip: context.tr('Écouter', 'Play'),
                      icon: const Icon(Icons.play_circle_outline_rounded),
                      onPressed: () => _listenTikTok(context),
                    )
                  : service.canDownload && platform == SocialPlatform.youtube
                      ? (find.downloading
                          ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                          : IconButton(
                              tooltip: context.tr('Télécharger', 'Download'),
                              icon: const Icon(Icons.download_rounded),
                              onPressed: () => service.enqueue([find]),
                            ))
                      : const Icon(Icons.more_horiz_rounded),
      onTap: () => _actions(context),
    );
  }

  Future<void> _listenTikTok(BuildContext context) async {
    final service = context.read<AccountsService>();
    final player = context.read<PlayerController>();
    final library = context.read<Library>();
    showSnack(context, context.tr('Recherche du son…', 'Looking up the sound…'));
    final res = await service.addLinks(find.url);
    final t = res.firstOrNull?.track;
    if (t != null) {
      library.linkFind(find, t);
      await player.playTrack(t);
    } else if (context.mounted) {
      showSnack(context, context.tr('Son introuvable : ${res.firstOrNull?.error ?? 'page TikTok illisible'}', 'Sound not found: ${res.firstOrNull?.error ?? 'unreadable TikTok page'}'));
    }
  }

  Future<void> _actions(BuildContext context) async {
    final library = context.read<Library>();
    final choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(find.title ?? find.url, maxLines: 2, overflow: TextOverflow.ellipsis)),
          ListTile(leading: const Icon(Icons.open_in_new_rounded), title: Text(context.tr('Ouvrir dans l\'app d\'origine', 'Open in original app')), onTap: () => Navigator.pop(sheet, 'open')),
          if (const [SocialPlatform.tiktok, SocialPlatform.youtube].contains(detectPlatform(find.url)))
            ListTile(
              leading: const Icon(Icons.subtitles_outlined),
              title: Text(context.tr('Récupérer la légende', 'Fetch caption')),
              subtitle: Text(context.tr('Envoie ce lien au service d\'aperçu de ${platformName(detectPlatform(find.url))}', 'Sends this link to ${platformName(detectPlatform(find.url))}\'s preview service')),
              onTap: () => Navigator.pop(sheet, 'caption'),
            ),
          ListTile(leading: const Icon(Icons.link_rounded), title: Text(context.tr('Associer à un titre de ma bibliothèque', 'Link to a track in my library')), onTap: () => Navigator.pop(sheet, 'link')),
          ListTile(leading: const Icon(Icons.edit_outlined), title: Text(context.tr('Noter le titre du morceau', 'Note the song title')), onTap: () => Navigator.pop(sheet, 'rename')),
          ListTile(leading: const Icon(Icons.music_note_rounded), title: Text(context.tr('Chercher dans Apple Music', 'Search Apple Music')), onTap: () => Navigator.pop(sheet, 'apple')),
          ListTile(leading: const Icon(Icons.graphic_eq_rounded), title: Text(context.tr('Chercher dans Spotify', 'Search Spotify')), onTap: () => Navigator.pop(sheet, 'spotify')),
          if (find.found)
            ListTile(leading: const Icon(Icons.link_off_rounded), title: Text(context.tr('Remettre « à trouver »', 'Mark as not found')), onTap: () => Navigator.pop(sheet, 'unlink')),
          ListTile(leading: const Icon(Icons.delete_outline_rounded), title: Text(context.tr('Supprimer', 'Delete')), onTap: () => Navigator.pop(sheet, 'delete')),
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    final term = find.searchTerm;
    switch (choice) {
      case 'open':
        await launchUrl(Uri.parse(find.url), mode: LaunchMode.externalApplication);
      case 'caption':
        final n = await library.fetchPreviews([find]);
        if (context.mounted) showSnack(context, n == 0 ? context.tr('Légende indisponible (vidéo privée, supprimée ou hors ligne)', 'Caption unavailable (private, deleted or offline)') : context.tr('Légende récupérée', 'Caption fetched'));
      case 'link':
        final t = await pickLibraryTrack(context, initial: term);
        if (t != null) library.linkFind(find, t);
      case 'rename':
        final name = await promptText(context, title: context.tr('Titre du morceau', 'Song title'), initial: term, hint: context.tr('Titre — Artiste', 'Title — Artist'), ok: 'OK');
        if (name != null) library.renameFind(find, name);
      case 'apple':
        await launchUrl(appleMusicSearch(term.isEmpty ? '' : term), mode: LaunchMode.externalApplication);
      case 'spotify':
        await launchUrl(spotifySearch(term), mode: LaunchMode.externalApplication);
      case 'unlink':
        library.linkFind(find, null);
        library.setFindExternal(find, null);
      case 'delete':
        library.deleteFind(find);
    }
  }
}

/// Choisir un titre de la bibliothèque (recherche instantanée).
Future<Track?> pickLibraryTrack(BuildContext context, {String initial = ''}) {
  final library = context.read<Library>();
  var query = initial;
  return showDialog<Track>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, setState) {
      final results = query.trim().isEmpty ? library.recentlyAdded : library.search(query).take(30).toList();
      return AlertDialog(
        title: Text(context.tr('Associer à un titre', 'Link to a track')),
        content: SizedBox(
          width: 420,
          height: 420,
          child: Column(children: [
            TextField(
              autofocus: true,
              controller: TextEditingController(text: initial),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.tr('Titre, artiste…', 'Title, artist…')),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(children: [
                for (final t in results)
                  ListTile(
                    leading: Artwork(artwork: t.artwork, size: 40, radius: 6, seed: t.title),
                    title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(t.displayArtist, maxLines: 1),
                    onTap: () => Navigator.pop(d, t),
                  ),
              ]),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('Annuler', 'Cancel')))],
      );
    }),
  );
}

/// Colle un ou plusieurs liens depuis le presse-papiers (ou saisis à la main).
Future<void> pasteLinks(BuildContext context) => addLinksFlow(context);

/// Vidéos enregistrées avec le bouton officiel de l'app : seul le son est gardé.
/// Sur iPhone, le sélecteur ouvre la photothèque.
Future<void> importSavedVideos(BuildContext context) async {
  final files = await FilePicker.pickFiles(
    dialogTitle: context.tr('Choisir des vidéos enregistrées', 'Choose saved videos'),
    type: Platform.isIOS ? FileType.video : FileType.any,
  );
  if (!context.mounted) return;
  final paths = files.map((f) => f.path).whereType<String>().where(isSupportedMedia).toList();
  if (paths.isEmpty) return;
  await importWithEstimate(context, paths, forceCopy: true);
}

/// Export officiel TikTok (Paramètres › Télécharger tes données) ou Instagram
/// (Espace comptes › Télécharger tes informations) : ZIP, JSON ou TXT.
Future<void> importSocialExport(BuildContext context) async {
  final library = context.read<Library>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Importer tes favoris', 'Import your favorites')),
      content: Text(context.tr(
          '1. Dans TikTok : Profil › ☰ › Paramètres et confidentialité › Compte › Télécharger tes données (format JSON).\n'
              '   Dans Instagram : Espace comptes › Tes informations › Télécharger tes informations (JSON).\n'
              '2. Quand le fichier est prêt (quelques minutes à quelques jours), télécharge-le.\n'
              '3. Choisis-le ici : FLŌ lit seulement les liens et les dates, rien n\'est envoyé.',
          '1. In TikTok: Profile › ☰ › Settings and privacy › Account › Download your data (JSON format).\n'
              '   In Instagram: Accounts Center › Your information › Download your information (JSON).\n'
              '2. When the file is ready (minutes to days), download it.\n'
              '3. Pick it here: FLŌ only reads links and dates, nothing is sent.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Choisir le fichier', 'Choose file'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['zip', 'json', 'txt']);
  final path = files.firstOrNull?.path;
  if (path == null || !context.mounted) return;

  List<FindEntry> entries;
  try {
    entries = readSocialExport(path);
  } catch (e) {
    if (context.mounted) showSnack(context, context.tr('Fichier illisible : $e', 'Unreadable file: $e'));
    return;
  }
  // Sons favoris TikTok : directement des sons jouables du compte TikTok.
  final service = context.read<AccountsService>();
  final sounds = entries.where((e) => e.platform == SocialPlatform.tiktok && e.kind == FindKind.sound).length;
  if (sounds > 0 && service.tiktok != null) {
    final n = await service.importFavoriteSoundsExport(path);
    entries = entries.where((e) => !(e.platform == SocialPlatform.tiktok && e.kind == FindKind.sound)).toList();
    if (context.mounted) {
      showSnack(context, context.tr('$n son(s) favori(s) TikTok ajouté(s) : noms tout de suite, images et audio en arrière-plan', '$n TikTok favorite sound(s) added: names now, images and audio in the background'));
    }
  }
  final social = entries.where((e) => e.platform != SocialPlatform.other).toList();
  if (!context.mounted) return;
  if (social.isEmpty && sounds > 0) return;
  if (social.isEmpty) {
    showSnack(context, context.tr('Aucun lien TikTok ou Instagram trouvé dans ce fichier', 'No TikTok or Instagram link found in this file'));
    return;
  }
  final picked = await chooseHowMany(context, social);
  if (picked == null || !context.mounted) return;
  final n = library.addFinds(picked);
  showSnack(context, context.tr('$n lien(s) ajouté(s) à « À trouver »', '$n link(s) added to “To find”'));
}

/// Choix des catégories et du nombre (50, 100, 200, 500 ou tous), les plus récents d'abord.
Future<List<FindEntry>?> chooseHowMany(BuildContext context, List<FindEntry> all) {
  final kinds = <FindKind, int>{};
  for (final e in all) {
    kinds[e.kind] = (kinds[e.kind] ?? 0) + 1;
  }
  final selected = kinds.keys.toSet();
  int? limit = 100;
  return showDialog<List<FindEntry>>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, setState) {
      final pool = all.where((e) => selected.contains(e.kind)).toList();
      final count = limit == null ? pool.length : (pool.length < limit! ? pool.length : limit!);
      return AlertDialog(
        title: Text(context.tr('${all.length} lien(s) trouvé(s)', '${all.length} link(s) found')),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final k in kinds.keys)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: selected.contains(k),
                title: Text('${kindName(context, k)} (${kinds[k]})'),
                onChanged: (v) => setState(() => v == true ? selected.add(k) : selected.remove(k)),
              ),
            const SizedBox(height: 8),
            Text(context.tr('Combien, les plus récents d\'abord ?', 'How many, most recent first?')),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final n in const [50, 100, 200, 500, 0])
                ChoiceChip(
                  label: Text(n == 0 ? context.tr('Tous', 'All') : '$n'),
                  selected: (limit ?? 0) == n,
                  onSelected: (_) => setState(() => limit = n == 0 ? null : n),
                ),
            ]),
            const SizedBox(height: 12),
            Text(
              context.tr('Seuls les liens sont enregistrés : aucun espace audio n\'est utilisé.', 'Only links are saved: no audio storage is used.'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('Annuler', 'Cancel'))),
          FilledButton(
            onPressed: count == 0 ? null : () => Navigator.pop(d, pool.take(count).toList()),
            child: Text(context.tr('Ajouter $count lien(s)', 'Add $count link(s)')),
          ),
        ],
      );
    }),
  );
}

/// iPhone : les liens dont le morceau est déjà dans Musique (Apple Music,
/// téléchargé ou non) sont marqués trouvés : pas de doublon, rien à retélécharger.
Future<void> matchWithIphoneMusic(BuildContext context) async {
  final library = context.read<Library>();
  try {
    if (await IphoneMusic.authorize() != 'authorized') {
      if (context.mounted) showSnack(context, context.tr('Autorise l\'accès à Musique dans les réglages', 'Allow Music access in Settings'));
      return;
    }
    final songs = await IphoneMusic.songs();
    var n = 0;
    for (final f in library.finds.where((f) => !f.found)) {
      final s = matchNoted<IphoneSong>(f.title, songs, (s) => s.title, (s) => s.artist);
      if (s == null) continue;
      library.setFindExternal(f, 'applemusic:${s.id}|${s.title} — ${s.artist}');
      n++;
    }
    if (context.mounted) {
      showSnack(context, n == 0
          ? context.tr('Aucun lien trouvé dans Musique (note le titre des liens pour les retrouver)', 'No link found in Music (note link titles to match them)')
          : context.tr('$n lien(s) déjà dans Musique : rien à retélécharger', '$n link(s) already in Music: nothing to re-download'));
    }
  } catch (e) {
    if (context.mounted) showSnack(context, '$e');
  }
}

/// Récupère les légendes de plusieurs liens, après confirmation (envoi à TikTok / YouTube).
Future<void> fetchCaptions(BuildContext context, List<Find> finds) async {
  final library = context.read<Library>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Récupérer ${finds.length} légende(s) ?', 'Fetch ${finds.length} caption(s)?')),
      content: Text(context.tr(
          'FLŌ envoie ces liens au service d\'aperçu public de TikTok ou de YouTube pour lire la légende et l\'auteur de chaque vidéo. Rien d\'autre n\'est envoyé. Les titres YouTube « Artiste - Titre » servent à retrouver le morceau automatiquement.',
          'FLŌ sends these links to TikTok\'s or YouTube\'s public preview service to read each video\'s caption and author. Nothing else is sent. YouTube “Artist - Title” titles are used to find the song automatically.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Récupérer', 'Fetch'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  showSnack(context, context.tr('Récupération des légendes…', 'Fetching captions…'));
  final n = await library.fetchPreviews(finds);
  if (context.mounted) {
    showSnack(context, context.tr('$n légende(s) récupérée(s) sur ${finds.length}', '$n of ${finds.length} caption(s) fetched'));
  }
}
