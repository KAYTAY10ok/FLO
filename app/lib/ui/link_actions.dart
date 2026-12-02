import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/accounts_service.dart';
import '../core/smart_import.dart';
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
  if (extractUrls(text).isEmpty || !context.mounted) return;
  final service = context.read<AccountsService>();
  final player = context.read<PlayerController>();
  showSnack(context, context.tr('Recherche du son…', 'Looking up the sound…'));
  final results = await service.addLinks(text);
  if (!context.mounted || results.isEmpty) return;
  final tracks = [for (final r in results) ?r.track];
  final finds = results.where((r) => r.track == null).toList();
  if (tracks.length == 1 && finds.isEmpty) {
    final t = tracks.single;
    showSnack(context, context.tr('« ${t.title} » ajouté à ta bibliothèque', '“${t.title}” added to your library'),
        action: context.tr('Écouter', 'Play'), onAction: () => player.playTrack(t));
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
