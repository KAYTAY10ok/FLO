import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import 'analysis/analysis_service.dart';
import 'core/accounts_service.dart';
import 'core/backup.dart';
import 'core/database.dart';
import 'core/downloader.dart';
import 'core/library.dart';
import 'core/paths.dart';
import 'core/settings.dart';
import 'core/share_inbox.dart';
import 'core/storage.dart';
import 'platform/google_sign_in.dart';
import 'platform/incoming_links.dart';
import 'platform/system_media.dart';
import 'platform/tiktok_web.dart';
import 'platform/tray_service.dart';
import 'platform/window_service.dart';
import 'player/deck.dart';
import 'player/player_controller.dart';
import 'ui/app.dart';
import 'ui/i18n.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Liens partagés depuis TikTok (« Partager › FLŌ ») : écoutés dès le
  // départ, y compris celui qui ouvre l'app.
  IncomingLinks.instance.start();
  MediaKit.ensureInitialized();
  await WindowService.instance.init();

  final paths = await FloPaths.init();
  // Sauvegarde choisie avant le redémarrage (changement d'installation) :
  // restaurée avant d'ouvrir la bibliothèque et les réglages.
  try {
    await Backup(paths).applyPending();
  } catch (e) {
    debugPrint('Restauration : $e');
  }
  final settings = await Settings.load();
  final db = FloDatabase.open(paths.databasePath);
  final library = Library(db, paths, settings);
  final player = PlayerController(library: library, settings: settings, deckFactory: MediaKitDeck.new);
  await player.restore();
  final adaptive = AdaptiveTheme(player, settings);
  // Analyse audio en arrière-plan (tempo, tonalité, énergie) pour AutoRemix et Smart Queue.
  final analysis = AnalysisService(library, settings);
  player.analysisOf = analysis.of;
  analysis.upcoming = () => [?player.current?.id, ...player.queue.upcoming.take(5)];
  player.addListener(() {
    final next = player.queue.peekNext();
    if (next != null && analysis.of(next) == null) analysis.prioritize([?player.current?.id, next]);
  });
  unawaited(SystemMedia.attach(player));
  // Libellés de l'icône de notification Windows, selon la langue choisie.
  final english = FloLanguage.resolve(settings.language) == 'en';
  unawaited(TrayService.attach(player, tr: (fr, en) => english ? en : fr));

  // Comptes YouTube / TikTok et téléchargements (yt-dlp sur ordinateur seulement).
  // TikTok : connexion dans l'app, vue web cachée (WebView2 sur Windows, WebKit sur iPhone).
  final tiktokReady = await TikTokWeb.init(p.join(paths.support.path, 'webview'));
  final accounts = AccountsService(
    library: library,
    settings: settings,
    downloader: AudioDownloader.supported ? AudioDownloader(toolsDir: p.join(paths.support.path, 'tools'), cookiesBrowser: settings.cookiesBrowser) : null,
    signIn: () => GoogleSignIn.signIn(settings),
    youtubeClient: () => GoogleSignIn.clientFor(settings),
    tiktok: tiktokReady ? TikTokWeb.instance : null,
  );

  // Son TikTok dont le lien audio manque ou a expiré : relu sur sa page.
  player.refreshSource = accounts.refreshSound;
  // Son TikTok : audio téléchargé et vérifié avant la lecture (cache).
  player.prepareSource = accounts.audioFor;
  library.trimCloudCache();

  // Envois à FLŌ (TikTok › Partager › FLŌ, liens collés) : ajoutés en
  // arrière-plan, sans écran à attendre ; notification si FLŌ n'est pas à l'écran.
  final links = IncomingLinks.instance;
  final inbox = ShareInbox(
    accounts: accounts,
    settings: settings,
    notify: (r) async {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) return;
      await links.notify('FLŌ', r.message(english: FloLanguage.resolve(settings.language) == 'en'));
    },
  );
  links.forward(inbox.add);
  // Envois restés en attente (FLŌ fermé pendant l'ajout, pas de réseau).
  unawaited(inbox.run());
  // Téléchargements : la file gardée reprend au lancement et au retour.
  accounts.onDownloading = keepAwake;
  accounts.resumeDownloads();
  AppLifecycleListener(onResume: () {
    unawaited(inbox.run());
    accounts.resumeDownloads();
    // Sur téléphone, FLŌ peut rester ouvert des jours : cache gardé sous la limite.
    library.trimCloudCache();
  });

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: library),
      ChangeNotifierProvider.value(value: player),
      ChangeNotifierProvider.value(value: adaptive),
      ChangeNotifierProvider.value(value: analysis),
      ChangeNotifierProvider.value(value: accounts),
      ChangeNotifierProvider.value(value: WindowService.instance),
      ChangeNotifierProvider.value(value: links),
      ChangeNotifierProvider.value(value: inbox),
    ],
    child: const FloApp(),
  ));

  // Nouveaux fichiers dans les dossiers suivis / le dossier Documents iOS.
  unawaited(library.rescan().whenComplete(analysis.start));
  // Nouveaux favoris des comptes connectés (et miniatures manquantes).
  // puis anciens liens TikTok « à trouver » convertis en sons jouables.
  unawaited(accounts.syncAll().whenComplete(() async {
    await accounts.fetchMissingPreviews();
    await accounts.resolveTikTokFinds();
    // Export TikTok téléchargé depuis la dernière ouverture (Téléchargements
    // sur ordinateur, dossier FLŌ de l'app Fichiers sur iPhone) : importé.
    await accounts.scanForTikTokExport(folders: Platform.isIOS ? [paths.documents] : null);
    // Export demandé à TikTok à la connexion : récupéré et importé dès qu'il est prêt.
    await accounts.checkExport();
  }));
  Timer.periodic(const Duration(minutes: 30), (_) => accounts.checkExport());
}
