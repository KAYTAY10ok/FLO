import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';

/// Comment avoir ses sons TikTok dans FLŌ : connexion (import automatique,
/// mais TikTok prend son temps), liens en attendant, et Partager › FLŌ.
class TikTokTips extends StatelessWidget {
  const TikTokTips({super.key, this.light = false});

  /// Texte clair sur fond sombre (introduction).
  final bool light;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final text = light ? Colors.white : t.colorScheme.onSurface;
    final soft = light ? Colors.white70 : t.colorScheme.onSurfaceVariant;
    Widget tip(IconData icon, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: FloColors.accent, size: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(color: text, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(body, style: TextStyle(color: soft, fontSize: 14, height: 1.35)),
              ]),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      tip(
        Icons.account_circle_rounded,
        context.tr('1. Connecte ton compte TikTok', '1. Connect your TikTok account'),
        context.tr(
            'Comptes › Ajouter un compte › TikTok. FLŌ demande alors tes sons favoris à TikTok, tout seul. '
                'TikTok met du temps avant d\'autoriser l\'import : de quelques heures à quelques jours. FLŌ vérifie de lui-même et les importe dès qu\'ils sont prêts.',
            'Accounts › Add an account › TikTok. FLŌ then asks TikTok for your favorite sounds on its own. '
                'TikTok takes a while before allowing the import: a few hours to a few days. FLŌ checks by itself and imports them once ready.'),
      ),
      tip(
        Icons.link_rounded,
        context.tr('2. En attendant : ajoute par lien', '2. Meanwhile: add by link'),
        context.tr('Dans TikTok, sur un son ou une vidéo : Partager › Copier le lien. Dans FLŌ : « Coller un lien ». Le son arrive avec son nom et son image, prêt à écouter.',
            'In TikTok, on a sound or a video: Share › Copy link. In FLŌ: “Paste a link”. The sound arrives with its name and image, ready to play.'),
      ),
      if (Platform.isAndroid)
        tip(
          Icons.share_rounded,
          context.tr('3. Encore plus simple : Partager › FLŌ', '3. Even simpler: Share › FLŌ'),
          context.tr(
              'Dans TikTok : Partager › Plus › FLŌ. Tu restes sur TikTok : FLŌ ajoute le son tout seul à « Envoyés à FLŌ » et te prévient. '
                  'Astuce : garde FLŌ épinglé dans la liste de partage pour l\'avoir en premier.',
              'In TikTok: Share › More › FLŌ. You stay on TikTok: FLŌ adds the sound to “Sent to FLŌ” on its own and lets you know. '
                  'Tip: pin FLŌ in the share list to have it first.'),
        )
      else if (Platform.isIOS || !light)
        tip(
          Icons.ios_share_rounded,
          context.tr('3. Encore plus simple : Partager › FLŌ', '3. Even simpler: Share › FLŌ'),
          context.tr(
              'Sur iPhone, dans TikTok : Partager › Autres (…) › FLŌ. Tu restes sur TikTok : FLŌ ajoute le son tout seul à « Envoyés à FLŌ » et te prévient. '
                  'Astuce : dans la rangée des apps, touche « Plus » › Modifier et ajoute FLŌ aux favoris pour l\'avoir en premier.',
              'On iPhone, in TikTok: Share › More (…) › FLŌ. You stay on TikTok: FLŌ adds the sound to “Sent to FLŌ” on its own and lets you know. '
                  'Tip: in the apps row, tap “More” › Edit and add FLŌ to favorites to have it first.'),
        ),
    ]);
  }
}

/// Fiche « Tes sons TikTok » (une fois après la mise à jour, ou depuis
/// l'onglet Ajouter).
Future<void> showTikTokTips(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        // Texte qui défile, bouton toujours visible en bas.
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('Tes sons TikTok dans FLŌ', 'Your TikTok sounds in FLŌ'), style: Theme.of(sheet).textTheme.titleLarge),
                const SizedBox(height: 16),
                const TikTokTips(),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: () => Navigator.pop(sheet), child: Text(context.tr('Compris', 'Got it'))),
        ]),
      ),
    ),
  );
}
