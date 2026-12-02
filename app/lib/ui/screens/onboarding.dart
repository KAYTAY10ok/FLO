import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/settings.dart';
import '../i18n.dart';
import '../import_actions.dart';
import '../theme.dart';
import '../widgets/common.dart';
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

  void _next() {
    if (_page < 2) {
      _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    } else {
      _finish();
    }
  }

  void _finish() {
    context.read<Settings>().onboardingDone = true;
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
            colors: [Color(0xFF1A1F3A), FloColors.night, Color(0xFF2A1420)],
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
                        ? context.tr('Importe des fichiers MP3, AAC, FLAC, WAV, Ogg… ou dépose-les dans le dossier FLŌ de l\'app Fichiers. Tes fichiers restent sur cet iPhone, aucun compte n\'est nécessaire.',
                            'Import MP3, AAC, FLAC, WAV, Ogg… files, or drop them into the FLŌ folder in the Files app. Your files stay on this iPhone, no account needed.')
                        : context.tr('Importe des fichiers ou choisis un dossier : FLŌ le surveillera. Tu peux aussi glisser-déposer. Aucun compte n\'est nécessaire.',
                            'Import files or choose a folder: FLŌ will watch it. You can also drag and drop. No account needed.'),
                    child: Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
                      FilledButton.icon(onPressed: () => importFiles(context), icon: const Icon(Icons.audio_file_rounded), label: Text(context.tr('Importer des fichiers', 'Import files'))),
                      if (!Platform.isIOS)
                        FilledButton.tonalIcon(onPressed: () => importFolder(context), icon: const Icon(Icons.folder_open_rounded), label: Text(context.tr('Choisir un dossier', 'Choose a folder'))),
                    ]),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Row(children: [
                for (var i = 0; i < 3; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.only(right: 6),
                    width: i == _page ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(color: i == _page ? FloColors.indigo : Colors.white24, borderRadius: BorderRadius.circular(4)),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: _next,
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16)),
                  child: Text(_page == 0 ? context.tr('Commencer', 'Get started') : (_page == 2 ? context.tr('Terminer', 'Done') : context.tr('Suivant', 'Next'))),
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
            Container(width: 64, height: 4, decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), gradient: const LinearGradient(colors: [FloColors.indigo, FloColors.coral, FloColors.amber]))),
            const SizedBox(height: 28),
            Text(context.tr('Toute ta musique.\nSans frontières.\nSans interruption.', 'All your music.\nNo borders.\nNo interruptions.'),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700, height: 1.3)),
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
            Icon(icon, size: 56, color: FloColors.indigo),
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
