import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/settings.dart';
import 'i18n.dart';
import 'screens/onboarding.dart';
import 'shell.dart';
import 'theme.dart';

class FloApp extends StatelessWidget {
  const FloApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final adaptive = context.watch<AdaptiveTheme>();
    final platform = MediaQuery.platformBrightnessOf(context);
    return MaterialApp(
      title: 'FLŌ',
      debugShowCheckedModeBanner: false,
      theme: FloTheme.build(settings: settings, adaptive: adaptive, platform: platform),
      themeAnimationDuration: settings.reduceMotion ? Duration.zero : const Duration(milliseconds: 500),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(settings.textScale)),
          disableAnimations: settings.reduceMotion || MediaQuery.of(context).disableAnimations,
        ),
        child: FloLanguage(english: FloLanguage.resolve(settings.language) == 'en', child: child!),
      ),
      home: settings.onboardingDone ? const Shell() : const _FirstRun(),
    );
  }
}

class _FirstRun extends StatelessWidget {
  const _FirstRun();
  @override
  Widget build(BuildContext context) => const OnboardingScreen();
}
