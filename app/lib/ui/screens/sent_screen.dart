import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/accounts_service.dart';
import '../../core/share_inbox.dart';
import '../i18n.dart';
import '../theme.dart';

/// « Vidéo envoyée » : montré quand l'extension « Partager › FLŌ » a dû
/// ouvrir FLŌ. Le son est ajouté en arrière-plan ; un gros bouton ramène
/// à TikTok.
class SentScreen extends StatelessWidget {
  const SentScreen({super.key});

  /// Rouvre TikTok là où on l'a laissé.
  static Future<void> backToTikTok() async {
    for (final scheme in const ['snssdk1233://', 'tiktok://']) {
      try {
        if (await launchUrl(Uri.parse(scheme), mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final inbox = context.watch<ShareInbox>();
    final last = inbox.last;
    final status = inbox.working || last == null
        ? context.tr('FLŌ ajoute le son à « ${AccountsService.sentPlaylist} »…', 'FLŌ is adding the sound to “${AccountsService.sentPlaylist}”…')
        : last.message(english: context.isEnglish);
    return Scaffold(
      // Défilable : petit iPhone, paysage ou grand texte.
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight > 56 ? box.maxHeight - 56 : 0),
              child: IntrinsicHeight(
                child: Column(
                  children: [
                    const Spacer(),
                    const Icon(Icons.check_circle_rounded, size: 96, color: FloColors.accent),
                    const SizedBox(height: 20),
                    Text(context.tr('Vidéo envoyée à FLŌ', 'Video sent to FLŌ'), textAlign: TextAlign.center, style: t.textTheme.headlineSmall),
                    const SizedBox(height: 10),
                    Text(
                      status,
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.tr('Tu peux retourner sur TikTok : l\'ajout continue tout seul.', 'You can go back to TikTok: adding continues on its own.'),
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodySmall,
                    ),
                    const Spacer(),
                    SizedBox(
                      width: double.infinity,
                      height: 64,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(context).maybePop();
                          backToTikTok();
                        },
                        icon: const Icon(Icons.arrow_back_rounded, size: 28),
                        label: Text(context.tr('Retour à TikTok', 'Back to TikTok'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(context.tr('Rester dans FLŌ', 'Stay in FLŌ'))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
