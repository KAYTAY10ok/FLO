import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';

import 'core/database.dart';
import 'core/library.dart';
import 'core/paths.dart';
import 'core/settings.dart';
import 'platform/system_media.dart';
import 'platform/tray_service.dart';
import 'platform/window_service.dart';
import 'player/deck.dart';
import 'player/player_controller.dart';
import 'ui/app.dart';
import 'ui/i18n.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await WindowService.instance.init();

  final paths = await FloPaths.init();
  final settings = await Settings.load();
  final db = FloDatabase.open(paths.databasePath);
  final library = Library(db, paths, settings);
  final player = PlayerController(library: library, settings: settings, deckFactory: MediaKitDeck.new);
  await player.restore();
  final adaptive = AdaptiveTheme(player, settings);
  unawaited(SystemMedia.attach(player));
  // Libellés de l'icône de notification Windows, selon la langue choisie.
  final english = FloLanguage.resolve(settings.language) == 'en';
  unawaited(TrayService.attach(player, tr: (fr, en) => english ? en : fr));

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: library),
      ChangeNotifierProvider.value(value: player),
      ChangeNotifierProvider.value(value: adaptive),
      ChangeNotifierProvider.value(value: WindowService.instance),
    ],
    child: const FloApp(),
  ));

  // Nouveaux fichiers dans les dossiers suivis / le dossier Documents iOS.
  unawaited(library.rescan());
}
