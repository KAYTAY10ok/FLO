import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../import_actions.dart';
import '../navigation.dart';
import '../screens/accounts_screen.dart';
import '../screens/iphone_music_screen.dart';
import '../screens/smart_import_screen.dart';
import '../../core/device.dart';

/// Toutes les façons d'ajouter de la musique, bien visibles :
/// fichiers, musique de l'iPhone / Apple Music, dossier Musique de Windows,
/// favoris TikTok / Instagram et liens (Smart Import).
class SourcesPanel extends StatelessWidget {
  const SourcesPanel({super.key, this.compact = false, this.actionContext, this.onPicked});

  /// Version en rangée défilante (accueil avec bibliothèque non vide).
  final bool compact;

  /// Contexte utilisé pour ouvrir les pages (celui de l'onglet, pas d'une feuille).
  final BuildContext? actionContext;

  /// Appelé avant l'action (ex. fermer la feuille).
  final VoidCallback? onPicked;

  List<_Source> _sources(BuildContext context) => [
        if (Platform.isIOS)
          _Source(
            icon: Icons.library_music_rounded,
            title: context.tr('Musique de l\'iPhone', 'iPhone Music'),
            subtitle: context.tr('Apple Music et titres déjà sur l\'iPhone, sans retélécharger', 'Apple Music and tracks already on your iPhone, no re-download'),
            onTap: () => pushPage(context, const IphoneMusicScreen()),
          ),
        _Source(
          icon: Icons.account_circle_rounded,
          title: context.tr('Comptes YouTube / TikTok', 'YouTube / TikTok accounts'),
          subtitle: context.tr('Tes favoris proposés avec nom et image', 'Your favorites suggested with name and image'),
          onTap: () => pushPage(context, const AccountsScreen()),
        ),
        _Source(
          icon: Icons.link_rounded,
          title: context.tr('Liens et vidéos', 'Links and videos'),
          subtitle: context.tr('Coller un lien, son d\'une vidéo enregistrée', 'Paste a link, audio from a saved video'),
          onTap: () => pushPage(context, const SmartImportScreen()),
        ),
        if (Platform.isWindows)
          _Source(
            icon: Icons.folder_special_rounded,
            title: context.tr('Dossier Musique', 'Music folder'),
            subtitle: context.tr('Les fichiers déjà sur ce PC', 'Files already on this PC'),
            onTap: () => importWindowsMusicFolder(context),
          ),
        _Source(
          icon: Icons.audio_file_rounded,
          title: context.tr('Fichiers', 'Files'),
          subtitle: Platform.isIOS
              ? context.tr('Depuis l\'app Fichiers, iCloud Drive…', 'From the Files app, iCloud Drive…')
              : Platform.isAndroid
                  ? context.tr('Musique du téléphone, export TikTok (zip), Drive…', 'Music on your phone, TikTok export (zip), Drive…')
                  : context.tr('MP3, FLAC, WAV… (ou glisse-dépose)', 'MP3, FLAC, WAV… (or drag and drop)'),
          onTap: () => importFiles(context),
        ),
        if (!isPhone)
          _Source(
            icon: Icons.create_new_folder_rounded,
            title: context.tr('Autre dossier', 'Other folder'),
            subtitle: context.tr('Suivi automatiquement', 'Watched automatically'),
            onTap: () => importFolder(context),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final sources = [
      for (final src in _sources(actionContext ?? context))
        _Source(icon: src.icon, title: src.title, subtitle: src.subtitle, onTap: () {
          onPicked?.call();
          src.onTap();
        }),
    ];
    if (compact) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      return SizedBox(
        height: 96 * scale.clamp(1.0, 1.6) + 16,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: sources.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          // Largeur des cartes : lisible sur iPhone, sans trop s'étaler sur ordinateur.
          itemBuilder: (context, i) => SizedBox(
            width: (MediaQuery.sizeOf(context).width * 0.74).clamp(240.0, 300.0),
            child: _SourceCard(source: sources[i], compact: true),
          ),
        ),
      );
    }
    return Column(children: [for (final s in sources) Padding(padding: const EdgeInsets.only(bottom: 10), child: _SourceCard(source: s))]);
  }
}

class _Source {
  const _Source({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.source, this.compact = false});
  final _Source source;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: source.onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(source.icon, size: 26, color: t.colorScheme.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(source.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(source.subtitle, maxLines: compact ? 1 : 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: t.colorScheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// Feuille « Ajouter de la musique » (bouton + de la bibliothèque).
Future<void> showSourcesSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('Ajouter de la musique', 'Add music'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            // Les pages s'ouvrent dans l'onglet (contexte de la page), après fermeture de la feuille.
            SourcesPanel(actionContext: context, onPicked: () => Navigator.pop(sheet)),
          ]),
        ),
      ),
    );
