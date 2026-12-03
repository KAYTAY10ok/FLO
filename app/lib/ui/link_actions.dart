import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/accounts_service.dart';
import '../core/smart_import.dart';
import 'theme.dart';
import '../core/models.dart';
import '../core/library.dart';
import '../player/player_controller.dart';
import 'i18n.dart';
import 'widgets/common.dart';

/// Ajoute un ou plusieurs liens (TikTok, YouTube, Instagram…) :
/// le lien copié est pris tel quel, sinon un champ s'ouvre pour le coller.
/// Un lien TikTok devient aussitôt un son jouable (nom, image), avec
/// « Écouter » dans le message ; les autres vont dans « À trouver ».
Future<void> addLinksFlow(BuildContext context) async {
  final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
  if (!context.mounted) return;
  var text = clip;
  if (extractUrls(clip).isEmpty) {
    final typed = await promptText(
      context,
      title: context.tr('Ajouter un lien', 'Add a link'),
      hint: 'https://www.tiktok.com/…',
      ok: context.tr('Ajouter', 'Add'),
    );
    text = typed ?? '';
  }
  if (!context.mounted) return;
  await addLinksText(context, text);
}

/// Ajoute les liens d'un texte (collé, ou reçu par « Partager › FLŌ »).
Future<void> addLinksText(BuildContext context, String text) async {
  if (extractUrls(text).isEmpty || !context.mounted) return;
  final service = context.read<AccountsService>();
  final player = context.read<PlayerController>();
  showSnack(context, context.tr('Recherche du son…', 'Looking up the sound…'));
  final results = await service.addLinks(text);
  if (!context.mounted || results.isEmpty) return;
  final tracks = [for (final r in results) ?r.track];
  final finds = results.where((r) => r.track == null).toList();
  if (tracks.length == 1 && finds.isEmpty) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await showAddedSound(context, tracks.single);
  } else if (tracks.isNotEmpty) {
    showSnack(
      context,
      context.tr('${tracks.length} son(s) ajouté(s)${finds.isEmpty ? '' : ', ${finds.length} lien(s) à trouver'}',
          '${tracks.length} sound(s) added${finds.isEmpty ? '' : ', ${finds.length} link(s) to find'}'),
      action: context.tr('Écouter', 'Play'),
      onAction: () => player.playTracks(tracks),
    );
  } else {
    final why = finds.map((r) => r.error).whereType<String>().firstOrNull;
    showSnack(
      context,
      why == null
          ? context.tr('Lien ajouté à « À trouver »', 'Link added to “To find”')
          : context.tr('Son introuvable ($why) : lien gardé dans « À trouver »', 'Sound not found ($why): link kept in “To find”'),
    );
  }
}

/// Fiche du son qui vient d'être ajouté : image, nom, auteur, et les deux
/// gestes utiles (écouter, télécharger pour le hors ligne).
Future<void> showAddedSound(BuildContext context, Track t) {
  final library = context.read<Library>();
  final service = context.read<AccountsService>();
  final player = context.read<PlayerController>();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (sheet) {
      final th = Theme.of(sheet);
      final width = MediaQuery.sizeOf(sheet).width;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Artwork(artwork: t.artwork, size: (width * 0.5).clamp(140.0, 220.0), radius: FloRadius.sm, seed: t.title),
            const SizedBox(height: 16),
            Text(t.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: th.textTheme.titleLarge),
            if (t.artist.isNotEmpty) Text(t.artist, textAlign: TextAlign.center, style: th.textTheme.bodyMedium?.copyWith(color: th.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            Text(context.tr('Ajouté à ta bibliothèque', 'Added to your library'), style: th.textTheme.bodySmall),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheet);
                    player.playTrack(t);
                  },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(context.tr('Écouter', 'Play')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: library.isCloud(t)
                      ? () {
                          Navigator.pop(sheet);
                          service.downloadSounds([t]);
                          showSnack(context, context.tr('Téléchargement de « ${t.title} »…', 'Downloading “${t.title}”…'));
                        }
                      : null,
                  icon: const Icon(Icons.download_rounded),
                  label: Text(context.tr('Télécharger', 'Download')),
                ),
              ),
            ]),
          ]),
        ),
      );
    },
  );
}
