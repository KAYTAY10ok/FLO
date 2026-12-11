import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/settings.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/sources_panel.dart';
import '../widgets/tiktok_tips.dart';
import '../backup_actions.dart';
import 'settings_screen.dart';

/// Premier lancement (E0) : bienvenue, thème, musique. Tout peut être passé.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;

  static const _count = 4;

  void _next() {
    if (_page < _count - 1) {
      _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    } else {
      _finish();
    }
  }

  void _finish() {
    context.read<Settings>()
      ..onboardingDone = true
      ..tiktokTipsSeen = true;
    if (Navigator.canPop(context)) Navigator.pop(context);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1C1C1E), FloColors.night, Color(0xFF1A0E12)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: _finish, child: Text(context.tr('Passer', 'Skip'), style: const TextStyle(color: Colors.white70))),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  _page0(context),
                  _Step(
                    icon: Icons.palette_rounded,
                    title: context.tr('Choisis ton ambiance', 'Pick your vibe'),
                    body: context.tr('Le thème adaptatif prend les couleurs de chaque pochette. Tu pourras changer à tout moment.',
                        'The adaptive theme takes the colors of each cover. You can change it anytime.'),
                    child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                      for (final m in FloThemeMode.values)
                        ChoiceChip(label: Text(themeName(context, m)), selected: s.themeMode == m, onSelected: (_) => s.themeMode = m),
                    ]),
                  ),
                  _Step(
                    icon: Icons.library_music_rounded,
                    title: context.tr('Ajoute ta musique', 'Add your music'),
                    body: Platform.isIOS
                        ? context.tr('Apple Music et la musique déjà sur ton iPhone, tes favoris TikTok et Instagram, ou tes fichiers. Rien n\'est retéléchargé, aucun compte FLŌ n\'est nécessaire.',
                            'Apple Music and music already on your iPhone, your TikTok and Instagram favorites, or your files. Nothing is re-downloaded, no FLŌ account needed.')
                        : Platform.isAndroid
                            ? context.tr('Tes favoris TikTok et Instagram, ou la musique de ton téléphone. Aucun compte FLŌ n\'est nécessaire.',
                                'Your TikTok and Instagram favorites, or the music on your phone. No FLŌ account needed.')
                            : context.tr('Ton dossier Musique, tes favoris TikTok et Instagram, ou tes fichiers (tu peux aussi glisser-déposer). Aucun compte FLŌ n\'est nécessaire.',
                            'Your Music folder, your TikTok and Instagram favorites, or your files (drag and drop works too). No FLŌ account needed.'),
                    child: const SourcesPanel(),
                  ),
                  _Step(
                    icon: Icons.music_note_rounded,
                    title: context.tr('Tes sons TikTok', 'Your TikTok sounds'),
                    body: context.tr('Trois façons de les avoir dans FLŌ, avec leur nom et leur image.',
                        'Three ways to get them in FLŌ, with name and image.'),
                    child: const TikTokTips(light: true),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Row(children: [
                for (var i = 0; i < _count; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.only(right: 6),
                    width: i == _page ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(color: i == _page ? FloColors.accent : Colors.white24, borderRadius: BorderRadius.circular(4)),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: _next,
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16)),
                  child: Text(_page == 0 ? context.tr('Commencer', 'Get started') : (_page == _count - 1 ? context.tr('Terminer', 'Done') : context.tr('Suivant', 'Next'))),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _page0(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const FloLogo(size: 72, color: Colors.white),
            const SizedBox(height: 16),
            Container(width: 64, height: 4, decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: FloColors.accent)),
            const SizedBox(height: 28),
            Text(context.tr('Toute ta musique.\nSans frontières.\nSans interruption.', 'All your music.\nNo borders.\nNo interruptions.'),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 28),
            // Nouvelle installation (SideStore, nouvel iPhone) : tout retrouver.
            TextButton.icon(
              onPressed: () => restoreBackupFlow(context),
              icon: const Icon(Icons.restore_rounded, color: Colors.white70),
              label: Text(context.tr('Tu avais déjà FLŌ ? Restaurer tes données', 'Had FLŌ before? Restore your data'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            ),
          ]),
        ),
      );
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.title, required this.body, required this.child});
  final IconData icon;
  final String title;
  final String body;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: FloColors.accent),
            const SizedBox(height: 20),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Text(body, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 16, height: 1.4)),
            const SizedBox(height: 28),
            child,
          ]),
        ),
      ),
    );
  }
}
