import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/accounts_service.dart';
import '../../core/library.dart';
import '../../core/models.dart';
import '../../core/smart_import.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/sources_panel.dart';
import 'accounts_screen.dart';
import 'smart_import_screen.dart';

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
    final t = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(
        title: Text(account?.name ?? context.tr('Ajouter', 'Add')),
        actions: const [AccountButton()],
      ),
      body: CustomScrollView(slivers: [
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
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: width >= 1100 ? 5 : (width >= 840 ? 4 : 2),
                mainAxisSpacing: 14,
                crossAxisSpacing: 12,
                childAspectRatio: 0.72,
              ),
              delegate: SliverChildBuilderDelegate(childCount: items.length, (context, i) => _FavoriteCard(find: items[i])),
            ),
          ),
        ] else if (accounts.isNotEmpty)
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
      borderRadius: BorderRadius.circular(14),
      onTap: () => _menu(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: find.thumbnail == null
                  ? Artwork(artwork: null, radius: 14, seed: find.url, icon: platformIcon(platform), fill: true)
                  : Image.network(
                      find.thumbnail!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Artwork(artwork: null, radius: 14, seed: find.url, icon: platformIcon(platform), fill: true),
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

/// Raccourci pour ouvrir l'onglet Ajouter.
void openAddScreen(BuildContext context) => pushPage(context, const AddScreen());
