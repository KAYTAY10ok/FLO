// Affichage selon la taille de la fenêtre : chaque écran est ouvert à
// plusieurs tailles (petit iPhone → grand écran) et avec un texte agrandi.
// Le moindre débordement (bandes jaunes et noires) fait échouer le test.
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
import 'package:flo/ui/screens/add_screen.dart';
import 'package:flo/ui/screens/downloads_screen.dart';
import 'package:flo/ui/screens/recognize_screen.dart';
import 'package:flo/ui/screens/sent_screen.dart';
import 'package:flo/ui/screens/detail_screens.dart';
import 'package:flo/ui/screens/duplicates_screen.dart';
import 'package:flo/ui/screens/home_screen.dart';
import 'package:flo/ui/screens/library_screen.dart';
import 'package:flo/ui/screens/search_screen.dart';
import 'package:flo/ui/screens/settings_screen.dart';
import 'package:flo/ui/screens/smart_editor.dart';
import 'package:flo/ui/screens/smart_import_screen.dart';
import 'package:flo/ui/screens/stats_screen.dart';
import 'package:flo/ui/screens/track_picker.dart';
import 'package:flo/ui/theme.dart';
import 'package:flo/ui/widgets/mini_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_controller_test.dart' show FakeDeck;

/// Tailles vérifiées : (nom, taille logique, échelle du texte).
const sizes = <(String, Size, double)>[
  ('petit iPhone', Size(320, 568), 1.0),
  ('iPhone', Size(390, 844), 1.0),
  ('iPhone texte agrandi', Size(390, 844), 1.35),
  ('grand iPhone', Size(430, 932), 1.0),
  ('iPhone paysage', Size(844, 390), 1.0),
  ('iPad', Size(768, 1024), 1.0),
  ('petite fenêtre Windows', Size(840, 560), 1.0),
  ('fenêtre Windows', Size(1280, 800), 1.0),
  ('grand écran', Size(1920, 1080), 1.0),
];

void main() {
  late Directory root;
  late Library library;
  late PlayerController player;
  late Settings settings;
  late IncomingLinks links;

  Future<Widget> app(double textScale) async {
    SharedPreferences.setMockInitialValues({
      'onboardingDone': true,
      'tiktokTipsSeen': true,
      'language': 'fr',
      'autoAnalyze': false,
      'textScale': textScale,
    });
    settings = await Settings.load();
    links = IncomingLinks(native: false);
    root = Directory.systemTemp.createTempSync('flo_layout');
    final db = FloDatabase.inMemory();
    for (var i = 1; i <= 12; i++) {
      final f = File('${root.path}/t$i.mp3')..writeAsStringSync('x');
      db.insertTrack(
        path: f.path,
        // Titres longs : les débordements se voient.
        title: i.isEven ? 'Une chanson au titre particulièrement long numéro $i (Remix étendu)' : 'Chanson $i',
        artist: i.isEven ? 'Un artiste avec un nom très très long' : 'Artiste ${i % 3}',
        album: 'Album ${i % 3}',
        genre: i.isEven ? 'Pop' : 'Rock',
        trackNumber: i,
        durationMs: 180000 + i * 1000,
      );
    }
    db.createPlaylist('Ma playlist avec un nom vraiment long pour tester', trackIds: [1, 2, 3, 4]);
    library = Library(db, FloPaths.forTest(root), settings);
    final tiktok = db.createAccount(SocialPlatform.tiktok, '@un_pseudo_tiktok_assez_long',
        auth: '{"session":"[]","uniqueId":"x","nickname":"Un pseudo affiché vraiment très long pour tester"}');
    await library.addCloudSounds([
      for (var i = 0; i < 7; i++)
        TikTokSound(id: '90$i', title: i.isEven ? 'son original - quelqu\'un avec un long pseudo $i' : 'Son $i', author: 'auteur$i', duration: const Duration(seconds: 40)),
    ], accountId: tiktok);
    final yt = db.createAccount(SocialPlatform.youtube, 'Chaîne YouTube');
    library.addFinds([
      for (var i = 0; i < 3; i++) FindEntry(url: 'https://www.youtube.com/watch?v=abcdefghij$i', kind: FindKind.like, title: 'Vidéo aimée avec un titre long $i', accountId: yt),
    ]);
    player = PlayerController(library: library, settings: settings, deckFactory: FakeDeck.new);
    final adaptive = AdaptiveTheme(player, settings);
    // Export TikTok demandé, en attente : sa carte s'affiche dans Ajouter et Comptes.
    final accounts = AccountsService(library: library, settings: settings)..needsExport.add(tiktok);
    settings.tiktokExportRequestedAt = DateTime.now().millisecondsSinceEpoch;
    return MultiProvider(providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: library),
      ChangeNotifierProvider.value(value: player),
      ChangeNotifierProvider.value(value: adaptive),
      ChangeNotifierProvider.value(value: WindowService.instance),
      ChangeNotifierProvider.value(value: links),
      ChangeNotifierProvider.value(value: AnalysisService(library, settings, decoder: (_, _) async => null)),
      ChangeNotifierProvider.value(value: accounts),
      ChangeNotifierProvider.value(value: ShareInbox(accounts: accounts, settings: settings)),
    ], child: const FloApp());
  }

  tearDown(() {
    player.dispose();
    root.deleteSync(recursive: true);
  });

  /// Écrans à vérifier : nom → ouverture depuis l'accueil.
  final screens = <String, Widget Function(Library l)?>{
    'Accueil': null,
    'Bibliothèque': (_) => const LibraryScreen(),
    'Recherche': (_) => const SearchScreen(),
    'Réglages': (_) => const SettingsScreen(),
    'Ajouter (favoris TikTok et YouTube)': (_) => const AddScreen(),
    'Comptes': (_) => const AccountsScreen(),
    'Smart Import': (_) => const SmartImportScreen(),
    'Statistiques': (_) => const StatsScreen(),
    'Doublons': (_) => const DuplicatesScreen(),
    'Playlist': (l) => PlaylistScreen(id: l.playlists.first.id),
    'Album': (l) => AlbumScreen(albumKey: l.albums.first.key),
    'Artiste': (l) => ArtistScreen(name: l.artists.first.name),
    'Liste intelligente': (_) => const SmartPlaylistEditor(),
    'Choix de titres': (l) => TrackPickerScreen(playlistId: l.playlists.first.id),
    'Téléchargements': (_) => const DownloadsScreen(),
    'Choix des sons à télécharger': (_) => const DownloadPickerScreen(),
    'Reconnaître': (_) => const RecognizeScreen(),
    'Vidéo envoyée': (_) => const SentScreen(),
  };

  for (final (sizeName, size, scale) in sizes) {
    group(sizeName, () {
      for (final MapEntry(key: name, value: build) in screens.entries) {
        testWidgets(name, (tester) async {
          tester.view.physicalSize = size * 2;
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(await app(scale));
          await tester.pumpAndSettle();
          // Un titre en cours : mini-lecteur et barre de lecture visibles.
          await player.playTracks(library.tracks, start: 1);
          await tester.pumpAndSettle();
          if (build != null) {
            final nav = Navigator.of(tester.element(find.byType(HomeScreen)));
            nav.push(MaterialPageRoute<void>(builder: (_) => build(library)));
            await tester.pumpAndSettle();
          }
          if (build != null && name.startsWith('Ajouter')) {
            expect(find.text('Sons favoris demandés à TikTok'), findsOneWidget, reason: 'carte de l\'export en attente');
          }
          // Fait défiler jusqu'en bas : tout le contenu est construit.
          final scrollables = find.byType(Scrollable);
          for (var i = 0; i < scrollables.evaluate().length && i < 3; i++) {
            final s = scrollables.at(i);
            final state = tester.state<ScrollableState>(s);
            if (state.position.axis != Axis.vertical) continue;
            state.position.jumpTo(state.position.maxScrollExtent);
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('Bibliothèque : chaque onglet', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(await app(scale));
        await tester.pumpAndSettle();
        await player.playTracks(library.tracks, start: 1);
        Navigator.of(tester.element(find.byType(HomeScreen))).push(MaterialPageRoute<void>(builder: (_) => const LibraryScreen()));
        await tester.pumpAndSettle();
        for (final tab in ['Albums', 'Artistes', 'Playlists', 'Favoris', 'Titres']) {
          await tester.tap(find.widgetWithText(Tab, tab));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: tab);
        }
      });

      testWidgets('Lecteur plein écran', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(await app(scale));
        await tester.pumpAndSettle();
        await player.playTracks(library.tracks, start: 1);
        await tester.pumpAndSettle();
        openNowPlaying(tester.element(find.byType(HomeScreen)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('Fiche « son ajouté »', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(await app(scale));
        await tester.pumpAndSettle();
        final cloud = library.allTracks.firstWhere(library.isCloud);
        showAddedSound(tester.element(find.byType(HomeScreen)), cloud);
        await tester.pumpAndSettle();
        expect(find.text('Écouter'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Curseur hors ligne', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(await app(scale));
        await tester.pumpAndSettle();
        showModalBottomSheet<int>(
          context: tester.element(find.byType(HomeScreen)),
          isScrollControlled: true,
          builder: (_) => OfflineCountPicker(total: 420, room: 100 * 1000000, sizeOf: (n) => n * 1000000),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Tous'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });
  }
}
