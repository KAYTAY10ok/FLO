import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/accounts_service.dart';
import '../../core/library.dart';
import '../../core/models.dart';
import '../../core/smart_import.dart';
import '../../core/storage.dart';
import '../../core/tiktok.dart' show DataExportState;
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../link_actions.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/sources_panel.dart';
import '../widgets/tiktok_tips.dart';
import 'accounts_screen.dart';
import 'smart_import_screen.dart';
import 'tiktok_export_screen.dart';
import '../theme.dart';

/// Onglet « Ajouter » : tes favoris des comptes connectés, avec nom et image,
/// prêts à ajouter ; puis les autres sources (fichiers, Musique, dossiers…).
class AddScreen extends StatelessWidget {
  const AddScreen({super.key, this.accountId});

  /// Limiter aux favoris d'un compte.
  final int? accountId;

  @override
  Widget build(BuildContext context) {
    final service = context.watch<AccountsService>();
    context.watch<Library>();
    final accounts = service.accounts;
    final account = accountId == null ? null : accounts.where((a) => a.id == accountId).firstOrNull;
    final items = service.suggestions(accountId: accountId);
    final tiktoks = accounts.where((a) => a.platform == SocialPlatform.tiktok && (accountId == null || a.id == accountId)).toList();
    final t = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(
        title: Text(account?.name ?? context.tr('Ajouter', 'Add')),
        actions: const [AccountButton()],
      ),
      body: CustomScrollView(slivers: [
        // Le plus direct : coller un lien TikTok (ou YouTube, Instagram…).
        if (accountId == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => addLinksFlow(context),
                icon: const Icon(Icons.content_paste_rounded),
                label: Text(context.tr('Coller un lien TikTok, YouTube…', 'Paste a TikTok, YouTube… link')),
              ),
            ),
          ),
        if (accounts.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.account_circle_rounded, size: 36),
                  title: Text(context.tr('Connecte YouTube ou TikTok', 'Connect YouTube or TikTok')),
                  subtitle: Text(context.tr('Tes favoris apparaîtront ici, avec leur nom et leur image.', 'Your favorites will show up here, with name and image.')),
                  trailing: FilledButton(onPressed: () => addAccount(context), child: Text(context.tr('Connecter', 'Connect'))),
                ),
              ),
            ),
          ),
        for (final a in tiktoks) ..._tiktokSection(context, a, width),
        if (items.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
              child: Row(children: [
                Expanded(child: Text(context.tr('Tes favoris (${items.length})', 'Your favorites (${items.length})'), style: t.textTheme.titleLarge)),
                if (service.canDownload)
                  FilledButton.tonalIcon(
                    onPressed: service.downloading ? service.cancelQueue : () => _addAll(context, items),
                    icon: Icon(service.downloading ? Icons.stop_rounded : Icons.download_rounded),
                    label: Text(service.downloading
                        ? context.tr('Arrêter (${service.queued})', 'Stop (${service.queued})')
                        : context.tr('Tout ajouter', 'Add all')),
                  ),
              ]),
            ),
          ),
          if (!service.canDownload)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  context.tr('Sur iPhone, le téléchargement se fait par FLŌ sur ton PC (dossier iCloud Drive partagé). Ici, touche un favori pour le retrouver dans Apple Music ou l\'associer à un titre.',
                      'On iPhone, downloading is done by FLŌ on your PC (shared iCloud Drive folder). Here, tap a favorite to find it in Apple Music or link it to a track.'),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverLayoutBuilder(
              builder: (context, c) => SliverGrid(
                gridDelegate: coverGridDelegate(context, c.crossAxisExtent, maxTile: 190, spacing: 12, runSpacing: 16, lines: 3),
                delegate: SliverChildBuilderDelegate(childCount: items.length, (context, i) => _FavoriteCard(find: items[i])),
              ),
            ),
          ),
        ] else if (accounts.isNotEmpty && tiktoks.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(context.tr('Tous tes favoris sont déjà dans FLŌ.', 'All your favorites are already in FLŌ.'), style: t.textTheme.bodyLarge),
            ),
          ),
        if (accountId == null) ...[
          SliverToBoxAdapter(child: SectionHeader(context.tr('Autres sources', 'Other sources'))),
          const SliverPadding(padding: EdgeInsets.symmetric(horizontal: 16), sliver: SliverToBoxAdapter(child: SourcesPanel())),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 140)),
      ]),
    );
  }

  /// Sons favoris TikTok d'un compte : écoute en ligne, ou hors ligne après téléchargement.
  List<Widget> _tiktokSection(BuildContext context, Account a, double width) {
    final service = context.watch<AccountsService>();
    final sounds = service.soundsOf(a);
    final t = Theme.of(context);
    final syncing = service.syncing.contains(a.id);
    final library = context.read<Library>();
    final offline = sounds.where((s) => !library.isCloud(s)).length;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
          child: Row(children: [
            AccountAvatar(avatar: a.avatar, radius: 18, icon: Icons.music_video_rounded),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('Sons favoris', 'Favorite sounds'), style: t.textTheme.titleLarge),
                Text(
                  syncing
                      ? context.tr('${a.displayName} · récupération… ${service.syncProgress[a.id] ?? 0}', '${a.displayName} · fetching… ${service.syncProgress[a.id] ?? 0}')
                      : context.tr('${a.displayName} · ${sounds.length} son(s) · $offline hors ligne', '${a.displayName} · ${sounds.length} sound(s) · $offline offline'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ]),
            ),
            if (syncing) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
        ),
      ),
      if (sounds.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: () => context.read<PlayerController>().playTracks(sounds),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(context.tr('Tout écouter', 'Play all')),
              ),
              FilledButton.tonalIcon(
                onPressed: () => context.read<PlayerController>().playTracks(sounds, shuffle: true),
                icon: const Icon(Icons.shuffle_rounded),
                label: Text(context.tr('Aléatoire', 'Shuffle')),
              ),
              OutlinedButton.icon(
                onPressed: () => addTikTokSoundByLink(context, a),
                icon: const Icon(Icons.link_rounded),
                label: Text(context.tr('Lien', 'Link')),
              ),
              if (service.cloudQueued > 0)
                FilledButton.tonalIcon(
                  onPressed: service.cancelSoundDownloads,
                  icon: const Icon(Icons.stop_rounded),
                  label: Text(context.tr('Arrêter (${service.cloudQueued})', 'Stop (${service.cloudQueued})')),
                )
              else if (offline < sounds.length)
                FilledButton.tonalIcon(
                  onPressed: () => showOfflineSheet(context, a),
                  icon: const Icon(Icons.download_for_offline_rounded),
                  label: Text(context.tr('Hors ligne', 'Offline')),
                ),
            ]),
          ),
        ),
      // Carte de l'export : sans son encore, ou pendant une demande en cours.
      if (service.needsExport.contains(a.id) && !syncing && (sounds.isEmpty || service.exportStateOf(a) != null || service.exportBusy))
        SliverToBoxAdapter(child: _ExportCard(account: a, hasSounds: sounds.isNotEmpty))
      else if (sounds.isEmpty && !syncing)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(
              context.tr('Aucun son favori trouvé pour l\'instant. Ajoute des sons en favori sur TikTok puis actualise (↻ dans Comptes), ou colle un lien de son avec « Lien ».',
                  'No favorite sound found yet. Favorite sounds on TikTok then refresh (↻ in Accounts), or paste a sound link with “Link”.'),
              style: t.textTheme.bodySmall,
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        sliver: SliverLayoutBuilder(
          builder: (context, c) => SliverGrid(
            gridDelegate: coverGridDelegate(context, c.crossAxisExtent, maxTile: 160, minColumns: 3, spacing: 10, runSpacing: 14),
            delegate: SliverChildBuilderDelegate(childCount: sounds.length, (context, i) => _SoundCard(sounds: sounds, index: i, account: a)),
          ),
        ),
      ),
    ];
  }

  Future<void> _addAll(BuildContext context, List<Find> items) async {
    final service = context.read<AccountsService>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(context.tr('Ajouter ${items.length} favori(s) ?', 'Add ${items.length} favorite(s)?')),
        content: Text(context.tr(
            'Environ ${formatBytes(items.length * 5 * 1024 * 1024)} (≈ 5 Mo par titre). Chaque titre est vérifié avant : la file s\'arrête d\'elle-même si ta limite d\'espace est atteinte.',
            'About ${formatBytes(items.length * 5 * 1024 * 1024)} (≈ 5 MB per track). Each track is checked first: the queue stops by itself when your storage limit is reached.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Tout ajouter', 'Add all'))),
        ],
      ),
    );
    if (ok == true) service.enqueue(items);
  }
}

class _FavoriteCard extends StatelessWidget {
  const _FavoriteCard({required this.find});
  final Find find;

  @override
  Widget build(BuildContext context) {
    final service = context.read<AccountsService>();
    final t = Theme.of(context);
    final platform = detectPlatform(find.url);
    final title = find.title ?? find.caption ?? context.tr('Vidéo ${platformName(platform)}', '${platformName(platform)} video');
    final subtitle = [if (find.author != null) find.author!, platformName(platform)].join(' · ');
    final error = find.downloadError;
    return InkWell(
      borderRadius: BorderRadius.circular(FloRadius.sm),
      onTap: () => _menu(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(FloRadius.sm),
              child: find.thumbnail == null
                  ? Artwork(artwork: null, radius: FloRadius.sm, seed: find.url, icon: platformIcon(platform), fill: true)
                  : Image.network(
                      find.thumbnail!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Artwork(artwork: null, radius: FloRadius.sm, seed: find.url, icon: platformIcon(platform), fill: true),
                    ),
            ),
            Positioned(
              right: 6,
              bottom: 6,
              child: find.downloading
                  ? const CircleAvatar(radius: 18, child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : service.canDownload
                      ? IconButton.filled(
                          tooltip: context.tr('Ajouter', 'Add'),
                          style: IconButton.styleFrom(backgroundColor: t.colorScheme.onSurface, foregroundColor: t.colorScheme.surface),
                          icon: Icon(error != null ? Icons.refresh_rounded : Icons.add_rounded),
                          onPressed: () => service.enqueue([find]),
                        )
                      : const SizedBox.shrink(),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        Text(
          error ?? subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.textTheme.bodySmall?.copyWith(color: error != null ? t.colorScheme.error : t.colorScheme.onSurfaceVariant),
        ),
      ]),
    );
  }

  Future<void> _menu(BuildContext context) async {
    final service = context.read<AccountsService>();
    final library = context.read<Library>();
    final term = find.searchTerm;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (service.canDownload)
            ListTile(leading: const Icon(Icons.download_rounded), title: Text(context.tr('Ajouter à FLŌ', 'Add to FLŌ')), onTap: () => Navigator.pop(sheet, 'add')),
          ListTile(leading: const Icon(Icons.open_in_new_rounded), title: Text(context.tr('Ouvrir dans l\'app d\'origine', 'Open in original app')), onTap: () => Navigator.pop(sheet, 'open')),
          ListTile(leading: const Icon(Icons.music_note_rounded), title: Text(context.tr('Chercher dans Apple Music', 'Search Apple Music')), onTap: () => Navigator.pop(sheet, 'apple')),
          ListTile(leading: const Icon(Icons.link_rounded), title: Text(context.tr('Associer à un titre de ma bibliothèque', 'Link to a track in my library')), onTap: () => Navigator.pop(sheet, 'link')),
          ListTile(leading: const Icon(Icons.visibility_off_outlined), title: Text(context.tr('Ne plus proposer', 'Stop suggesting')), onTap: () => Navigator.pop(sheet, 'hide')),
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'add':
        service.enqueue([find]);
      case 'open':
        await launchUrl(Uri.parse(find.url), mode: LaunchMode.externalApplication);
      case 'apple':
        await launchUrl(appleMusicSearch(term), mode: LaunchMode.externalApplication);
      case 'link':
        final t = await pickLibraryTrack(context, initial: term);
        if (t != null) library.linkFind(find, t);
      case 'hide':
        library.deleteFind(find);
    }
  }
}

/// Le site TikTok n'affiche pas les sons favoris : l'export des données
/// TikTok les contient (« Favorite Sounds »). Étapes et bouton d'import.
class _ExportCard extends StatelessWidget {
  const _ExportCard({required this.account, required this.hasSounds});
  final Account account;
  final bool hasSounds;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final service = context.watch<AccountsService>();
    final state = service.exportStateOf(account);
    final busy = service.exportBusy;
    final waiting = state == DataExportState.requested || state == DataExportState.pending;
    final (title, body) = switch (state) {
      _ when busy => (
          context.tr('Demande de tes sons favoris à TikTok…', 'Asking TikTok for your favorite sounds…'),
          context.tr('FLŌ s\'en occupe en arrière-plan, tu peux continuer à écouter.', 'FLŌ handles it in the background, keep listening.'),
        ),
      DataExportState.requested || DataExportState.pending => (
          context.tr('Sons favoris demandés à TikTok', 'Favorite sounds requested from TikTok'),
          context.tr(
              'TikTok met du temps avant d\'autoriser l\'import (quelques heures à quelques jours) : FLŌ vérifie tout seul et importe tes sons dès qu\'ils sont prêts. En attendant, ajoute tes sons par lien'
                  '${Platform.isIOS ? ' ou avec TikTok › Partager › FLŌ' : ''}.',
              'TikTok takes a while before allowing the import (a few hours to a few days): FLŌ checks on its own and imports your sounds once ready. Meanwhile, add sounds by link'
                  '${Platform.isIOS ? ' or with TikTok › Share › FLŌ' : ''}.'),
        ),
      DataExportState.needsUser => (
          context.tr('Ton export TikTok est prêt', 'Your TikTok export is ready'),
          context.tr('TikTok demande une confirmation pour le télécharger : touche « Récupérer », FLŌ importe tout seul ensuite.',
              'TikTok asks for a confirmation to download it: tap “Fetch”, FLŌ imports it on its own afterwards.'),
        ),
      _ => (
          context.tr('TikTok ne montre pas tes sons favoris sur son site', 'TikTok doesn\'t show your favorite sounds on its website'),
          context.tr(
              'Ils sont dans l\'export de tes données TikTok. « Demander à TikTok » ouvre la bonne page dans FLŌ (déjà connectée) : choisis JSON, demande les données, FLŌ les importe tout seul quand elles sont prêtes.',
              'They are in your TikTok data export. “Request from TikTok” opens the right page in FLŌ (already signed in): pick JSON, request the data, FLŌ imports it on its own when ready.'),
        ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (busy || waiting) ...[
                busy
                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(Icons.schedule_rounded, size: 18, color: t.colorScheme.primary),
                const SizedBox(width: 8),
              ],
              Expanded(child: Text(title, style: t.textTheme.titleSmall)),
            ]),
            const SizedBox(height: 6),
            Text(body, style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (waiting)
                FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () async {
                          final n = await service.checkExport();
                          if (n == 0 && context.mounted) {
                            showSnack(context, context.tr('Pas encore prêt : FLŌ revérifiera tout seul.', 'Not ready yet: FLŌ will check again on its own.'));
                          }
                        },
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(context.tr('Vérifier maintenant', 'Check now')),
                )
              else
                FilledButton.icon(
                  onPressed: busy ? null : () => TikTokExportScreen.open(context, account: account),
                  icon: const Icon(Icons.download_rounded),
                  label: Text(state == DataExportState.needsUser ? context.tr('Récupérer', 'Fetch') : context.tr('Demander à TikTok', 'Request from TikTok')),
                ),
              if (waiting)
                OutlinedButton.icon(
                  onPressed: () => TikTokExportScreen.open(context, account: account),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(context.tr('Page TikTok', 'TikTok page')),
                ),
              OutlinedButton.icon(
                onPressed: () => importFavoriteSounds(context, account),
                icon: const Icon(Icons.file_open_rounded),
                label: Text(context.tr('J\'ai le fichier', 'I have the file')),
              ),
              // Sans son encore, le bouton « Lien » du haut n'est pas affiché.
              if (!hasSounds)
                OutlinedButton.icon(
                  onPressed: () => addTikTokSoundByLink(context, account),
                  icon: const Icon(Icons.link_rounded),
                  label: Text(context.tr('Ajouter un son par lien', 'Add a sound by link')),
                ),
              TextButton.icon(
                onPressed: () => showTikTokTips(context),
                icon: const Icon(Icons.help_outline_rounded),
                label: Text(context.tr('Comment faire ?', 'How does it work?')),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Importe l'export TikTok (ZIP ou JSON) : sons favoris du compte.
Future<void> importFavoriteSounds(BuildContext context, Account? a) async {
  // Tout type de fichier : sur iPhone, un filtre par extension grise parfois
  // le ZIP de l'export. Le contenu est vérifié ensuite.
  final files = await FilePicker.pickFiles(type: FileType.any);
  final path = files.firstOrNull?.path;
  if (path == null || !context.mounted) return;
  await importTikTokExportFile(context, path, into: a);
}

/// Lit l'export choisi ; s'il n'a pas de sons favoris, dit ce qu'il contient
/// et propose les sons des vidéos favorites ou aimées à la place.
Future<void> importTikTokExportFile(BuildContext context, String path, {Account? into}) async {
  final service = context.read<AccountsService>();
  ExportReport report;
  try {
    final preview = service.previewTikTokExport(path);
    int? limit;
    if (preview.sounds > 0) {
      // Beaucoup de sons : combien en ajouter, les plus récents d'abord.
      final total = preview.sounds;
      var pick = total;
      final ok = await showDialog<int>(
        context: context,
        builder: (d) => StatefulBuilder(
          builder: (d, setState) => AlertDialog(
            title: Text(context.tr('$total son(s) favori(s) trouvé(s)', '$total favorite sound(s) found')),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('Combien en ajouter, les plus récents d\'abord ?', 'How many to add, most recent first?')),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final n in [for (final m in const [100, 500, 1000, 5000]) if (m < total) m, total])
                  ChoiceChip(
                    label: Text(n == total ? context.tr('Tous ($n)', 'All ($n)') : '$n'),
                    selected: pick == n,
                    onSelected: (_) => setState(() => pick = n),
                  ),
              ]),
              const SizedBox(height: 10),
              Text(
                context.tr('Les noms et images arrivent au fil de l\'affichage ; un son se prépare en quelques secondes quand tu l\'écoutes.',
                    'Names and images arrive as you scroll; a sound gets ready in a few seconds when you play it.'),
                style: Theme.of(d).textTheme.bodySmall,
              ),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('Annuler', 'Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(d, pick), child: Text(context.tr('Ajouter', 'Add'))),
            ],
          ),
        ),
      );
      if (ok == null || !context.mounted) return;
      limit = ok >= total ? null : ok;
    }
    report = await service.importTikTokExport(path, into: into, limit: limit);
  } catch (e) {
    if (context.mounted) showSnack(context, context.tr('Fichier illisible : $e', 'Unreadable file: $e'));
    return;
  }
  if (!context.mounted) return;
  if (report.sounds > 0) {
    showSnack(context, context.tr('${report.sounds} son(s) favori(s) ajouté(s) : images et audio arrivent en arrière-plan',
        '${report.sounds} favorite sound(s) added: images and audio arrive in the background'));
    return;
  }
  final videos = report.videoLinks;
  var count = videos.length < 100 ? videos.length : 100;
  final go = await showDialog<int>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setState) => AlertDialog(
        title: Text(context.tr('Aucun son favori dans ce fichier', 'No favorite sound in this file')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(report.summary.isEmpty
                ? context.tr('FLŌ n\'a trouvé aucun lien TikTok. Choisis le fichier « user_data_tiktok.json » (ou le ZIP) de l\'export TikTok au format JSON.',
                    'FLŌ found no TikTok link. Pick the “user_data_tiktok.json” file (or the ZIP) of the TikTok JSON export.')
                : context.tr('FLŌ a lu dans ce fichier :', 'FLŌ read in this file:')),
            for (final e in report.summary.entries) Text('• ${e.key} : ${e.value}'),
            if (videos.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(context.tr('Ajouter à la place les sons de tes vidéos favorites et aimées (les plus récentes d\'abord) ?',
                  'Add the sounds of your favorite and liked videos instead (most recent first)?')),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final n in [for (final m in const [50, 100, 200]) if (m < videos.length) m, videos.length])
                  ChoiceChip(
                    label: Text(n == videos.length ? context.tr('Toutes ($n)', 'All ($n)') : '$n'),
                    selected: count == n,
                    onSelected: (_) => setState(() => count = n),
                  ),
              ]),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('Fermer', 'Close'))),
          if (videos.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(d, count), child: Text(context.tr('Ajouter ($count)', 'Add ($count)'))),
        ],
      ),
    ),
  );
  if (go == null || go <= 0 || !context.mounted) return;
  showSnack(context, context.tr('Lecture des sons de $go vidéo(s) en arrière-plan…', 'Reading the sounds of $go video(s) in the background…'));
  await service.importVideoSounds(videos.take(go).toList(), into: into);
}

/// Un son favori : image (photo de l'auteur), nom, auteur ; touche pour écouter.
class _SoundCard extends StatelessWidget {
  const _SoundCard({required this.sounds, required this.index, required this.account});
  final List<Track> sounds;
  final int index;
  final Account account;

  @override
  Widget build(BuildContext context) {
    final s = sounds[index];
    final t = Theme.of(context);
    final library = context.read<Library>();
    final service = context.watch<AccountsService>();
    final incomplete = library.needsDetails(s);
    if (incomplete) {
      // Son venu de l'export : nom, image et audio demandés dès qu'il s'affiche.
      WidgetsBinding.instance.addPostFrameCallback((_) => service.wantDetails([s], first: true));
    }
    final state = service.cloudDownloads[s.id];
    final playing = context.select<PlayerController, bool>((p) => p.current?.id == s.id);
    final cloud = library.isCloud(s);
    return InkWell(
      borderRadius: BorderRadius.circular(FloRadius.sm),
      onTap: () => context.read<PlayerController>().playTracks(sounds, start: index),
      onLongPress: () => _menu(context),
      onSecondaryTap: () => _menu(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            Artwork(artwork: s.artwork, radius: FloRadius.sm, seed: s.title, icon: Icons.music_note_rounded, fill: true),
            if (playing)
              DecoratedBox(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(FloRadius.sm), color: Colors.black45),
                child: const Center(child: Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 32)),
              ),
            Positioned(
              right: 6,
              bottom: 6,
              child: CircleAvatar(
                radius: 12,
                backgroundColor: Colors.black54,
                child: state == 'running' || state == 'queued'
                    ? const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Icon(
                        state != null ? Icons.error_outline_rounded : (cloud ? Icons.cloud_outlined : Icons.download_done_rounded),
                        size: 14,
                        color: Colors.white,
                      ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        Text(incomplete && s.artist == 'TikTok' ? context.tr('Chargement…', 'Loading…') : s.artist,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      ]),
    );
  }

  Future<void> _menu(BuildContext context) async {
    final s = sounds[index];
    final library = context.read<Library>();
    final service = context.read<AccountsService>();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.play_arrow_rounded), title: Text(context.tr('Écouter', 'Play')), onTap: () => Navigator.pop(sheet, 'play')),
          ListTile(leading: const Icon(Icons.queue_music_rounded), title: Text(context.tr('Lire ensuite', 'Play next')), onTap: () => Navigator.pop(sheet, 'next')),
          if (library.isCloud(s))
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: Text(context.tr('Télécharger (hors ligne)', 'Download (offline)')),
              subtitle: Text('≈ ${formatBytes(service.estimateBytes([s]))}'),
              onTap: () => Navigator.pop(sheet, 'download'),
            ),
          ListTile(leading: const Icon(Icons.open_in_new_rounded), title: Text(context.tr('Ouvrir dans TikTok', 'Open in TikTok')), onTap: () => Navigator.pop(sheet, 'open')),
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    final player = context.read<PlayerController>();
    switch (choice) {
      case 'play':
        await player.playTracks(sounds, start: index);
      case 'next':
        player.playNext([s]);
      case 'download':
        service.downloadSounds([s]);
      case 'open':
        final url = library.cloudOf(s.id)?.pageUrl;
        if (url != null) await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }
}

/// Ajoute un son TikTok à partir d'un lien (son ou vidéo), collé ou déjà copié.
Future<void> addTikTokSoundByLink(BuildContext context, Account a) async {
  final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
  if (!context.mounted) return;
  final field = TextEditingController(text: clip.contains('tiktok.com') ? clip : '');
  final url = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Ajouter un son TikTok', 'Add a TikTok sound')),
      content: TextField(
        controller: field,
        autofocus: true,
        decoration: InputDecoration(hintText: 'https://www.tiktok.com/music/…', labelText: context.tr('Lien du son ou de la vidéo', 'Sound or video link')),
        onSubmitted: (v) => Navigator.pop(d, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('Annuler', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(d, field.text.trim()), child: Text(context.tr('Ajouter', 'Add'))),
      ],
    ),
  );
  if (url == null || url.isEmpty || !context.mounted) return;
  final service = context.read<AccountsService>();
  showSnack(context, context.tr('Recherche du son…', 'Looking up the sound…'));
  try {
    final t = await service.addTikTokLink(a, resolveTikTokShare(url));
    if (context.mounted) {
      showSnack(context, t == null ? context.tr('Aucun son trouvé à ce lien', 'No sound found at this link') : context.tr('« ${t.title} » ajouté', '“${t.title}” added'));
    }
  } catch (e) {
    if (context.mounted) showSnack(context, context.tr('TikTok : $e', 'TikTok: $e'));
  }
}

/// Garde seulement le lien dans un texte partagé (« Regarde ce son … https://… »).
String resolveTikTokShare(String text) => RegExp(r'https?://\S+').firstMatch(text)?.group(0) ?? text;

/// Choix du nombre de sons à garder hors ligne : un curseur à glisser
/// (repères 50, 100, 200, 300, tous), avec l'espace nécessaire et disponible.
Future<void> showOfflineSheet(BuildContext context, Account a) async {
  final service = context.read<AccountsService>();
  final library = context.read<Library>();
  final todo = service.soundsOf(a).where(library.isCloud).toList();
  if (todo.isEmpty) return;
  final free = await freeDiskSpace(library.paths.musicDir.path);
  final limit = library.storageLimitBytes;
  int? room;
  if (free != null) room = free - minDeviceFreeBytes;
  if (limit != null) {
    final left = limit - library.libraryUsedBytes;
    room = room == null ? left : (left < room ? left : room);
  }
  if (!context.mounted) return;
  final pick = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => OfflineCountPicker(
      total: todo.length,
      room: room,
      sizeOf: (n) => service.estimateBytes(todo.take(n)),
    ),
  );
  if (pick != null && pick > 0) service.downloadSounds(todo.take(pick));
}

/// Curseur « combien de sons hors ligne » : glisse de gauche à droite.
class OfflineCountPicker extends StatefulWidget {
  const OfflineCountPicker({super.key, required this.total, required this.sizeOf, this.room});
  final int total;

  /// Place disponible (limite FLŌ et 1 Go libre), null si inconnue.
  final int? room;
  final int Function(int count) sizeOf;

  @override
  State<OfflineCountPicker> createState() => _OfflineCountPickerState();
}

class _OfflineCountPickerState extends State<OfflineCountPicker> {
  late int _count;

  static const _marks = [50, 100, 200, 300];

  /// Le plus grand nombre de sons qui tient dans la place disponible.
  int get _fitting {
    final room = widget.room;
    if (room == null) return widget.total;
    var lo = 0, hi = widget.total;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (widget.sizeOf(mid) <= room) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  @override
  void initState() {
    super.initState();
    final start = widget.total < 100 ? widget.total : 100;
    _count = start < _fitting ? start : _fitting;
    if (_count == 0) _count = widget.total < 1 ? 0 : 1;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final total = widget.total;
    final size = widget.sizeOf(_count);
    final fits = widget.room == null || size <= widget.room!;
    final marks = [for (final m in _marks) if (m < total) m, total];
    // Défilable : petit écran ou téléphone en paysage.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('Écouter hors ligne', 'Listen offline'), style: t.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(context.tr('Glisse pour choisir combien de sons garder sur l\'appareil (les plus récents d\'abord).',
              'Slide to choose how many sounds to keep on the device (most recent first).'), style: t.textTheme.bodySmall),
          const SizedBox(height: 20),
          Center(
            child: Text(
              _count == total ? context.tr('Tous · $_count sons', 'All · $_count sounds') : context.tr('$_count sons', '$_count sounds'),
              style: t.textTheme.headlineMedium,
            ),
          ),
          if (total > 1)
            Slider(
              key: const ValueKey('offline-count'),
              value: _count.toDouble(),
              min: 1,
              max: total.toDouble(),
              divisions: total - 1,
              label: '$_count',
              onChanged: (v) => setState(() => _count = v.round()),
            ),
          // Repères rapides : 50, 100, 200, 300, tous.
          Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: [
            for (final m in marks)
              ChoiceChip(
                label: Text(m == total ? context.tr('Tous', 'All') : '$m'),
                selected: _count == m,
                onSelected: (_) => setState(() => _count = m),
              ),
          ]),
          const SizedBox(height: 12),
          Text(
            [
              '≈ ${formatBytes(size)}',
              if (widget.room != null) context.tr('place disponible : ${formatBytes(widget.room! < 0 ? 0 : widget.room!)}', 'room available: ${formatBytes(widget.room! < 0 ? 0 : widget.room!)}'),
            ].join(' · '),
            style: t.textTheme.bodyMedium?.copyWith(color: fits ? t.colorScheme.onSurfaceVariant : t.colorScheme.error),
          ),
          if (!fits)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(context.tr('Pas assez de place : $_fitting son(s) au maximum.', 'Not enough room: $_fitting sound(s) at most.'),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error)),
            ),
          const SizedBox(height: 16),
          // Boutons : passent à la ligne sur un écran étroit.
          OverflowBar(alignment: MainAxisAlignment.end, spacing: 8, overflowAlignment: OverflowBarAlignment.end, children: [
            if (!fits && _fitting > 0)
              TextButton(onPressed: () => setState(() => _count = _fitting), child: Text(context.tr('Ajuster ($_fitting)', 'Fit ($_fitting)'))),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('Annuler', 'Cancel'))),
            FilledButton.icon(
              onPressed: fits && _count > 0 ? () => Navigator.pop(context, _count) : null,
              icon: const Icon(Icons.download_rounded),
              label: Text(context.tr('Télécharger', 'Download')),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Raccourci pour ouvrir l'onglet Ajouter.
void openAddScreen(BuildContext context) => pushPage(context, const AddScreen());
