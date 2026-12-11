import 'dart:io';

import 'package:flo/analysis/analysis_service.dart';
import 'package:flo/core/accounts_service.dart';
import 'package:flo/core/database.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/core/share_inbox.dart';
import 'package:flo/core/smart_import.dart';
import 'package:flo/core/tiktok.dart';
import 'package:flo/platform/incoming_links.dart';
import 'package:flo/platform/window_service.dart';
import 'package:flo/player/player_controller.dart';
import 'package:flo/ui/app.dart';
import 'package:flo/ui/link_actions.dart';
import 'package:flo/ui/screens/accounts_screen.dart';
import 'package:flo/ui/screens/library_screen.dart';
import 'package:flo/ui/screens/smart_editor.dart';
import 'package:flo/ui/screens/track_picker.dart';
import 'package:flo/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flo/ui/theme.dart';
import 'package:flo/ui/widgets/backdrop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_controller_test.dart' show FakeDeck;

void main() {
  late Directory root;
  late Library library;
  late PlayerController player;
  late Settings settings;
  late IncomingLinks links;
  late ShareInbox inbox;

  Future<Widget> app({bool onboardingDone = true, bool tipsSeen = true, int tracks = 6}) async {
    SharedPreferences.setMockInitialValues({'onboardingDone': onboardingDone, 'tiktokTipsSeen': tipsSeen, 'language': 'fr', 'autoAnalyze': false});
    settings = await Settings.load();
    links = IncomingLinks(native: false);
    root = Directory.systemTemp.createTempSync('flo_ui');
    final db = FloDatabase.inMemory();
    for (var i = 1; i <= tracks; i++) {
      final f = File('${root.path}/t$i.mp3')..writeAsStringSync('x');
      db.insertTrack(
        path: f.path,
        title: 'Chanson $i',
        artist: 'Artiste ${i % 2}',
        album: 'Album ${i % 3}',
        genre: i.isEven ? 'Pop' : 'Rock',
        trackNumber: i,
        durationMs: 180000 + i * 1000,
      );
    }
    if (tracks >= 3) db.createPlaylist('Ma playlist', trackIds: [1, 2, 3]);
    library = Library(db, FloPaths.forTest(root), settings);
    player = PlayerController(library: library, settings: settings, deckFactory: FakeDeck.new);
    final adaptive = AdaptiveTheme(player, settings);
    final accounts = AccountsService(
      library: library,
      settings: settings,
      fetchBytes: (url) async => null,
      // Téléchargement simulé : un vrai fichier audio (en-tête ID3).
      downloadFile: (url, dest, {headers}) async => File(dest).writeAsBytesSync([...'ID3'.codeUnits, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, ...List.filled(2000, 7)]),
    );
    inbox = ShareInbox(accounts: accounts, settings: settings);
    links.forward(inbox.add);
    return MultiProvider(providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: library),
      ChangeNotifierProvider.value(value: player),
      ChangeNotifierProvider.value(value: adaptive),
      ChangeNotifierProvider.value(value: WindowService.instance),
      ChangeNotifierProvider.value(value: links),
      ChangeNotifierProvider.value(value: AnalysisService(library, settings, decoder: (_, _) async => null)),
      ChangeNotifierProvider.value(value: accounts),
      ChangeNotifierProvider.value(value: inbox),
    ], child: const FloApp());
  }

  tearDown(() {
    player.dispose();
    root.deleteSync(recursive: true);
  });

  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('iPhone : onglets, bibliothèque, lecture, lecteur plein écran', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    expect(find.text('Ajouts récents'), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget); // barre d'onglets en verre

    await tester.tap(find.byIcon(Icons.library_music_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Chanson 1'), findsOneWidget);

    await tester.tap(find.text('Chanson 1'));
    await tester.pumpAndSettle();
    expect(player.current?.title, 'Chanson 1');
    expect(find.byIcon(Icons.pause_rounded), findsWidgets); // mini-lecteur

    // Onglets Albums / Artistes / Playlists / Favoris
    for (final tab in ['Albums', 'Artistes', 'Playlists', 'Favoris']) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
    }
    expect(find.text('Listes intelligentes'), findsNothing); // onglet Favoris affiché
    await tester.tap(find.widgetWithText(Tab, 'Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ma playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Lire'), findsOneWidget);

    // Lecteur plein écran
    await tester.tap(find.text('Chanson 1').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GestureDetector).first, warnIfMissed: false);
    await tester.pumpAndSettle();
  });

  testWidgets('iPhone : lecteur plein écran, file et paroles', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await player.playTracks(library.tracks);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chanson 1').first);
    await tester.pumpAndSettle();
    expect(find.text('EN LECTURE'), findsOneWidget);
    await tester.tap(find.byTooltip('File d\'attente'));
    await tester.pumpAndSettle();
    expect(find.text('À suivre'), findsOneWidget);
    expect(find.text('Chanson 2'), findsWidgets);
    await tester.tap(find.byIcon(Icons.lyrics_outlined).first);
    await tester.pumpAndSettle();
    expect(find.text('Pas de paroles'), findsOneWidget);
  });

  testWidgets('iPhone : recherche et réglages', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search_rounded).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'chanson 4');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Chanson 4'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('APPARENCE ET ACCESSIBILITÉ'), findsOneWidget);
    await tester.tap(find.text('OLED'));
    await tester.pumpAndSettle();
    expect(settings.themeMode.name, 'oled');
    final list = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Statistiques d\'écoute'), 300, scrollable: list);
    await tester.drag(list, const Offset(0, -250)); // sortir de sous la barre d'onglets
    await tester.pumpAndSettle();
    await tester.tap(find.text('Statistiques d\'écoute'));
    await tester.pumpAndSettle();
    expect(find.text('7 derniers jours (minutes)'), findsOneWidget);
  });

  testWidgets('Windows : barre latérale et barre de lecture', (tester) async {
    await setSize(tester, const Size(1280, 800));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Choisis un titre pour commencer'), findsOneWidget);
    await player.playTracks(library.tracks);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Mini-lecteur (Ctrl+Maj+M)'), findsOneWidget);
    await tester.tap(find.text('Bibliothèque'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Albums'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Album 1').first);
    await tester.pumpAndSettle();
    expect(find.text('Aléatoire'), findsOneWidget);
    await tester.tap(find.byTooltip('File d\'attente'));
    await tester.pumpAndSettle();
    expect(find.text('À suivre'), findsOneWidget);
  });

  testWidgets('iPhone : liste intelligente et égaliseur personnalisé', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.library_music_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(Tab, 'Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Playlists'));
    await tester.pumpAndSettle();
    final tab = find.descendant(of: find.byType(PlaylistsTab), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Nouvelle liste intelligente'), 200, scrollable: tab);
    await tester.drag(tab, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouvelle liste intelligente'));
    await tester.pumpAndSettle();
    final editor = find.descendant(of: find.descendant(of: find.byType(SmartPlaylistEditor), matching: find.byType(ListView)).first, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Aperçu : 6 titre(s)'), 300, scrollable: editor);
    expect(find.text('Aperçu : 6 titre(s)'), findsOneWidget);
    await tester.drag(editor, const Offset(0, 3000)); // retour en haut
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('smart-name')), 'Rock seulement');
    await tester.pumpAndSettle();
    expect(find.byType(SmartPlaylistEditor), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(SmartPlaylistEditor), matching: find.text('Tous')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rock').last);
    await tester.pumpAndSettle();
    expect(find.byType(SmartPlaylistEditor), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Aperçu : 3 titre(s)'), 300, scrollable: editor);
    expect(find.text('Aperçu : 3 titre(s)'), findsOneWidget);
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(library.customSmartPlaylists.single.name, 'Rock seulement');
    expect(library.evaluateSmart(library.customSmartPlaylists.single.rules).length, 3);

    settings.eqPreset = EqPreset.custom;
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    final list = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('14 kHz'), 300, scrollable: list);
    await tester.pumpAndSettle();
    expect(find.text('60 Hz'), findsOneWidget);
  });

  testWidgets('iPhone : Smart Import, sélection multiple et menu d\'un titre', (tester) async {
    await setSize(tester, const Size(390, 844));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': 'Écoute ça https://vm.tiktok.com/ZMabc/ !'};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();

    // Liens depuis l'accueil : coller un lien TikTok.
    await tester.tap(find.text('Liens'));
    await tester.pumpAndSettle();
    expect(find.text('À trouver (0)'), findsOneWidget);
    await tester.tap(find.text('Coller un lien'));
    await tester.pumpAndSettle();
    expect(library.finds.single.url, 'https://vm.tiktok.com/ZMabc/');
    expect(find.text('À trouver (1)'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Menu d'un titre : Partager et Supprimer le fichier présents.
    await tester.tap(find.byIcon(Icons.library_music_outlined));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Chanson 1'));
    await tester.pumpAndSettle();
    expect(find.text('Partager'), findsOneWidget);
    expect(find.text('Supprimer le fichier'), findsOneWidget);
    await tester.tapAt(const Offset(200, 40)); // fermer la feuille
    await tester.pumpAndSettle();

    // Nouvelle playlist → sélection multiple.
    await tester.ensureVisible(find.widgetWithText(Tab, 'Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouvelle playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Été');
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();
    expect(find.byType(TrackPickerScreen), findsOneWidget);
    await tester.tap(find.text('Chanson 2'));
    await tester.tap(find.text('Chanson 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajouter 2 titre(s)'));
    await tester.pumpAndSettle();
    final pl = library.playlists.firstWhere((p) => p.name == 'Été');
    expect(library.resolve(pl.trackIds).map((t) => t.title), ['Chanson 2', 'Chanson 3']);
  });

  testWidgets('iPhone : icône Compte et onglet Ajouter avec les favoris', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    final id = library.db.createAccount(SocialPlatform.tiktok, 'demo');
    library.addFinds([
      FindEntry(url: 'https://www.tiktok.com/music/Lune-7000000000000000001', kind: FindKind.sound, accountId: id),
      FindEntry(url: 'https://www.youtube.com/watch?v=abcdefghijk', kind: FindKind.like, title: 'Sora - Ambre', accountId: id),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Comptes').first);
    await tester.pumpAndSettle();
    expect(find.text('demo'), findsOneWidget);
    expect(find.text('Ajouter un compte'), findsOneWidget);
    await tester.tap(find.text('demo'));
    await tester.pumpAndSettle();
    expect(find.text('Tes favoris (2)'), findsOneWidget);
    expect(find.text('Lune'), findsOneWidget);
    expect(find.text('Sora - Ambre'), findsOneWidget);
  });

  testWidgets('iPhone (iOS) : une page ouverte a son propre fond opaque', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Comptes').first);
    await tester.pumpAndSettle();
    // Fond propre à la page (entre elle et son Navigator) : l'accueil
    // n'apparaît plus en dessous.
    var ownBackdrop = false;
    tester.element(find.byType(AccountsScreen)).visitAncestorElements((e) {
      if (e.widget is Backdrop) ownBackdrop = true;
      return e.widget is! Navigator;
    });
    expect(ownBackdrop, isTrue);
    expect(find.text('Ajouter un compte'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Partager › FLŌ (FLŌ ouvert en secours) : écran « Envoyé », ajout en arrière-plan', (tester) async {
    await setSize(tester, const Size(390, 844));
    final widget = await app();
    // Comme dans main() : à l'écoute avant runApp, donc avant le navigateur.
    links.start();
    addTearDown(links.dispose);
    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();
    // Partage depuis une autre app : texte + lien, comme TikTok l'envoie.
    const shared = 'Regarde ça https://www.youtube.com/watch?v=abcdefghijk';
    final message = const JSONMethodCodec().encodeMethodCall(
        MethodCall('pushRouteInformation', {'location': 'flo://add?text=${Uri.encodeQueryComponent(shared)}&via=open'}));
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation', message, (_) {});
    await tester.pumpAndSettle();
    expect(find.text('Vidéo envoyée à FLŌ'), findsOneWidget);
    expect(find.text('Retour à TikTok'), findsOneWidget);
    expect(library.finds.map((f) => f.url), contains('https://www.youtube.com/watch?v=abcdefghijk'));
    // L'écran suit l'ajout (fait en arrière-plan).
    expect(find.text('Lien ajouté à « À trouver »'), findsOneWidget);
    expect(links.pending, isEmpty);
    expect(settings.shareQueue, isEmpty, reason: 'envoi traité, plus en attente');
    // Le même partage reçu en double (canal natif + lien profond) : ajouté une fois.
    links.receive('flo://add?text=${Uri.encodeQueryComponent(shared)}');
    expect(links.pending, isEmpty);
    await tester.tap(find.text('Rester dans FLŌ'));
    await tester.pumpAndSettle();
    expect(find.text('Vidéo envoyée à FLŌ'), findsNothing);
  });

  testWidgets('Partager › FLŌ en restant sur TikTok : pas d\'écran, un message quand c\'est ajouté', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    // Lien déposé dans la boîte partagée par l'extension (via=inbox).
    links.receive('flo://add?text=${Uri.encodeQueryComponent('https://www.instagram.com/reel/ABC123/')}&via=inbox');
    await tester.pumpAndSettle();
    expect(find.text('Vidéo envoyée à FLŌ'), findsNothing);
    expect(find.text('Lien ajouté à « À trouver »'), findsOneWidget);
    expect(library.finds.map((f) => f.url), contains('https://www.instagram.com/reel/ABC123/'));
  });

  testWidgets('Lien collé : rien à attendre, ajouté en arrière-plan', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(Shell));
    await addLinksText(ctx, 'https://www.youtube.com/watch?v=zyxwvutsrqp');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(library.finds.map((f) => f.url), contains('https://www.youtube.com/watch?v=zyxwvutsrqp'));
    expect(find.text('Lien ajouté à « À trouver »'), findsOneWidget);
  });

  testWidgets('iPhone : sons favoris TikTok, écoute en ligne et curseur hors ligne', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    final id = library.db.createAccount(SocialPlatform.tiktok, '@demo', auth: '{"session":"[]","uniqueId":"demo"}');
    await tester.runAsync(() => library.addCloudSounds([
          for (var i = 0; i < 3; i++)
            TikTokSound(id: '800$i', title: 'Son favori $i', author: 'auteur$i', duration: const Duration(seconds: 40), playUrl: 'https://sf/son$i.mp3'),
        ], accountId: id));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Comptes').first);
    await tester.pumpAndSettle();
    expect(find.text('@demo'), findsOneWidget);
    expect(find.textContaining('3 son(s) favori(s)'), findsOneWidget);
    await tester.tap(find.text('@demo'));
    await tester.pumpAndSettle();
    expect(find.text('Sons favoris'), findsOneWidget);
    expect(find.text('Son favori 0'), findsOneWidget);
    expect(find.text('auteur0'), findsOneWidget);
    expect(find.text('Tout écouter'), findsOneWidget);
    await tester.tap(find.text('Son favori 1'));
    await tester.pumpAndSettle();
    expect(player.current?.title, 'Son favori 1');
    expect(library.playable(player.current!), 'https://sf/son1.mp3');
    // Mesure de l'espace libre (vraie entrée-sortie) avant d'ouvrir le curseur.
    await tester.runAsync(() async {
      await tester.tap(find.text('Hors ligne'));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(find.text('Écouter hors ligne'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Tous · 3 sons'), findsOneWidget);
  });

  testWidgets('Téléchargements : depuis la bibliothèque, tout ou une sélection, avec l\'espace', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    await tester.runAsync(() => library.addCloudSounds([
          for (var i = 0; i < 3; i++)
            TikTokSound(id: '900$i', title: 'À garder $i', author: 'auteur$i', duration: const Duration(seconds: 40), playUrl: 'https://sf/garder$i.mp3'),
        ]));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bibliothèque').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Téléchargements'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(find.text('3 en ligne seulement (écoutés par Internet)'), findsOneWidget);
    expect(find.text('Tout télécharger'), findsOneWidget);
    expect(find.textContaining('3 sons · ≈'), findsOneWidget);

    // Sélection : un seul son.
    await tester.tap(find.text('Choisir des sons…'));
    await tester.pumpAndSettle();
    expect(find.text('Coche des sons'), findsOneWidget);
    await tester.tap(find.text('À garder 1'));
    await tester.pump();
    expect(find.textContaining('Télécharger 1 · ≈'), findsOneWidget);
    final picked = library.tracks.firstWhere((t) => t.title == 'À garder 1');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('download-selected')));
      for (var i = 0; i < 100 && library.isCloud(library.byId(picked.id)!); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(library.isCloud(library.byId(picked.id)!), isFalse, reason: 'téléchargé');
    expect(find.text('2 en ligne seulement (écoutés par Internet)'), findsOneWidget);
    expect(find.text('1 sons sur l\'appareil'), findsOneWidget);
    expect(library.db.downloadQueue(), isEmpty);
  });

  testWidgets('Onglet Reconnaître (téléphone) : ce que TikTok sait, Shazam, YouTube, vrai titre', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app());
    late List<int> ids;
    await tester.runAsync(() async {
      ids = await library.addCloudSounds([
        const TikTokSound(id: '9100', title: 'son original - ami', author: 'ami', duration: Duration(seconds: 20), playUrl: 'https://sf/orig.mp3'),
        const TikTokSound(id: '9101', title: 'Nuit Bleue', author: 'Lune Rouge', album: 'Lune', duration: Duration(seconds: 20), playUrl: 'https://sf/nuit.mp3'),
      ]);
    });
    library.prependToPlaylist(AccountsService.sentPlaylist, [ids[0], ids[1]]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reconnaître'));
    await tester.pumpAndSettle();
    expect(find.text('son original - ami'), findsOneWidget);
    expect(find.textContaining('Son original : TikTok ne sait pas'), findsOneWidget);
    expect(find.text('Chercher sur YouTube'), findsNothing, reason: 'rien à chercher sans nom');

    await tester.tap(find.byKey(const ValueKey('recognize-shazam')));
    await tester.pumpAndSettle();
    expect(find.text('Reconnaître avec Shazam'), findsOneWidget);
    expect(find.text('Ouvrir l\'app Shazam'), findsOneWidget);
    await tester.tap(find.text('Compris'));
    await tester.pumpAndSettle();

    // Vrai titre noté après Shazam.
    await tester.tap(find.text('Noter le vrai titre'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Soleil Froid');
    await tester.enterText(find.byType(TextField).last, 'Les Vagues');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(library.byId(ids[0])!.title, 'Soleil Froid');
    expect(library.byId(ids[0])!.artist, 'Les Vagues');
    expect(find.text('Chercher sur YouTube'), findsOneWidget);

    // Autre son : musique du catalogue TikTok.
    await tester.tap(find.text('Nuit Bleue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('TikTok connaît cette musique'), findsOneWidget);
  });

  testWidgets('Premier lancement : introduction puis accueil', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app(onboardingDone: false, tracks: 0));
    await tester.pumpAndSettle();
    expect(find.text('FLŌ'), findsWidgets);
    expect(find.text('Tu avais déjà FLŌ ? Restaurer tes données'), findsOneWidget, reason: 'nouvelle installation : récupérer ses données');
    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();
    expect(find.text('Tu avais déjà FLŌ ? Restaurer tes données'), findsNothing, reason: 'seulement sur la première page');
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    // Dernière page : sons TikTok (délai de TikTok, liens en attendant).
    expect(find.text('2. En attendant : ajoute par lien'), findsOneWidget);
    expect(find.textContaining('TikTok met du temps avant d\'autoriser l\'import'), findsOneWidget);
    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();
    expect(find.text('Bienvenue dans FLŌ'), findsOneWidget);
    expect(settings.tiktokTipsSeen, isTrue, reason: 'pas de fiche en plus après l\'introduction');
    expect(find.text('Tes sons TikTok dans FLŌ'), findsNothing);
  });

  testWidgets('Après la mise à jour : conseils TikTok montrés une seule fois', (tester) async {
    await setSize(tester, const Size(390, 844));
    await tester.pumpWidget(await app(tipsSeen: false));
    await tester.pumpAndSettle();
    expect(find.text('Tes sons TikTok dans FLŌ'), findsOneWidget);
    expect(find.text('1. Connecte ton compte TikTok'), findsOneWidget);
    expect(settings.tiktokTipsSeen, isTrue);
    await tester.tap(find.text('Compris'));
    await tester.pumpAndSettle();
    expect(find.text('Tes sons TikTok dans FLŌ'), findsNothing);
  });
}
