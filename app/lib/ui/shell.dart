import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/accounts_service.dart';
import '../core/backup.dart';
import '../core/models.dart';
import '../core/library.dart';
import '../core/settings.dart';
import '../core/share_inbox.dart';
import '../platform/incoming_links.dart';
import '../platform/window_service.dart';
import '../player/player_controller.dart';
import 'i18n.dart';
import 'import_actions.dart';
import 'theme.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/recognize_screen.dart';
import 'screens/search_screen.dart';
import 'screens/sent_screen.dart';
import 'screens/settings_screen.dart';
import 'widgets/common.dart';
import 'widgets/mini_player.dart';
import 'widgets/tiktok_tips.dart';

/// Structure principale : barre d'onglets (iPhone) ou barre latérale (Windows),
/// avec un navigateur par onglet pour garder la position de chacun.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  final _navigators = List.generate(5, (_) => GlobalKey<NavigatorState>());
  final _searchFocus = FocusNode();
  bool _dragging = false;
  String? _shownError;

  late final _pages = <Widget>[
    const HomeScreen(),
    const LibraryScreen(),
    SearchScreen(focus: _searchFocus),
    const SettingsScreen(),
    const RecognizeScreen(),
  ];

  @override
  void initState() {
    super.initState();
    context.read<PlayerController>().addListener(_onPlayer);
    context.read<AccountsService>().addListener(_onAccounts);
    WidgetsBinding.instance.addObserver(this);
    // « Partager › FLŌ » : écran « Envoyé » si l'extension a dû ouvrir FLŌ,
    // et un message quand chaque envoi est ajouté (en arrière-plan).
    _links = context.read<IncomingLinks>()..addListener(_onLinks);
    _inbox = context.read<ShareInbox>()..addListener(_onInbox);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onLinks();
      _notices();
    });
  }

  /// Messages d'après mise à jour : sauvegarde restaurée, et une fois les
  /// conseils TikTok (délai de TikTok, liens, Partager › FLŌ).
  void _notices() {
    if (!mounted) return;
    final settings = context.read<Settings>();
    if (Backup.justRestored) {
      Backup.justRestored = false;
      showSnack(context, context.tr('Sauvegarde restaurée : tout est là', 'Backup restored: everything is here'));
    }
    if (!settings.tiktokTipsSeen) {
      settings.tiktokTipsSeen = true;
      showTikTokTips(context);
    }
    // iPhone : autorisation des notifications « son ajouté » (envois traités
    // pendant que FLŌ est en arrière-plan). Demandée une seule fois.
    if (!settings.notificationsAsked) {
      settings.notificationsAsked = true;
      _links.requestNotifications();
    }
  }

  late final IncomingLinks _links;
  late final ShareInbox _inbox;
  bool _sentShown = false;
  ShareResult? _shownResult;

  /// FLŌ ouvert par « Partager › FLŌ » : écran « Envoyé » avec retour à TikTok.
  void _onLinks() {
    if (!mounted) return;
    // « Ouvrir avec FLŌ » : chaque fichier va au bon endroit (export TikTok…).
    final files = _links.takeFiles();
    if (files.isNotEmpty) importAnyFiles(context, files);
    if (!_links.openedByShare || _sentShown) return;
    _links.openedByShare = false;
    _sentShown = true;
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const SentScreen())).whenComplete(() => _sentShown = false);
  }

  /// Envoi ajouté : message avec « Écouter » (pas d'écran à fermer).
  void _onInbox() {
    final r = _inbox.last;
    if (r == null || identical(r, _shownResult) || !mounted) return;
    _shownResult = r;
    if (_sentShown) return; // l'écran « Envoyé » affiche déjà le résultat
    final english = context.isEnglish;
    showSnack(
      context,
      r.message(english: english),
      action: r.ok ? context.tr('Écouter', 'Play') : null,
      onAction: r.ok ? () => context.read<PlayerController>().playTracks(r.tracks) : null,
    );
  }

  /// Au retour dans l'app (iPhone) : fichiers reçus via « Ouvrir avec FLŌ » ou
  /// déposés dans le dossier FLŌ de l'app Fichiers.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !Platform.isIOS) return;
    final library = context.read<Library>();
    // Export TikTok déposé dans le dossier FLŌ de l'app Fichiers : importé.
    context.read<AccountsService>().scanForTikTokExport(folders: [library.paths.documents]);
    library.rescan().then((p) {
      if (p == null || !mounted) return;
      final overLimit = library.storageLimitBytes != null && library.libraryUsedBytes > library.storageLimitBytes!;
      showSnack(
        context,
        overLimit
            ? context.tr('${p.added} fichier(s) reçu(s) · limite d\'espace dépassée', '${p.added} file(s) received · storage limit exceeded')
            : context.tr('${p.added} fichier(s) reçu(s)', '${p.added} file(s) received'),
      );
    });
  }

  @override
  void dispose() {
    _links.removeListener(_onLinks);
    _inbox.removeListener(_onInbox);
    WidgetsBinding.instance.removeObserver(this);
    _searchFocus.dispose();
    super.dispose();
  }

  /// Erreurs des comptes et téléchargements : toujours affichées.
  String? _shownAccountError;
  void _onAccounts() {
    final accounts = context.read<AccountsService>();
    final imported = accounts.exportImported;
    if (imported != null && mounted) {
      accounts.exportImported = null;
      showSnack(context, context.tr('Export TikTok importé : $imported son(s) favori(s)', 'TikTok export imported: $imported favorite sound(s)'));
    }
    final err = accounts.lastError;
    if (err != null && err != _shownAccountError && mounted) {
      _shownAccountError = err;
      showSnack(context, err);
    }
  }

  void _onPlayer() {
    final err = context.read<PlayerController>().lastError;
    if (err != null && err != _shownError && mounted) {
      _shownError = err;
      showSnack(context, err);
      context.read<PlayerController>().clearError();
      _shownError = null;
    }
  }

  void _select(int i) {
    if (i == _tab) {
      // Second appui : retour à la racine de l'onglet.
      _navigators[i].currentState?.popUntil((r) => r.isFirst);
    }
    setState(() => _tab = i);
    if (i == 2) Future.delayed(const Duration(milliseconds: 50), _searchFocus.requestFocus);
  }

  List<(IconData, IconData, String)> _destinations(BuildContext context, {bool phone = false}) => [
        (Icons.home_outlined, Icons.home_rounded, context.tr('Accueil', 'Home')),
        (Icons.library_music_outlined, Icons.library_music_rounded, context.tr('Bibliothèque', 'Library')),
        (Icons.search_rounded, Icons.manage_search_rounded, context.tr('Recherche', 'Search')),
        (Icons.settings_outlined, Icons.settings_rounded, context.tr('Réglages', 'Settings')),
        // Téléphone seulement : reconnaître un son (Shazam du téléphone).
        if (phone) (Icons.graphic_eq_outlined, Icons.graphic_eq_rounded, context.tr('Reconnaître', 'Recognize')),
      ];

  /// Onglet « Reconnaître » : sur iPhone et Android.
  static bool get _phone => defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;

  Widget _content() => IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < _pages.length; i++)
            HeroControllerScope.none(
              child: Navigator(
                key: _navigators[i],
                onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => _pages[i]),
              ),
            ),
        ],
      );

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    final p = context.read<PlayerController>();
    final s = context.read<Settings>();
    bool typing() => FocusManager.instance.primaryFocus?.context?.widget is EditableText;
    return {
      const SingleActivator(LogicalKeyboardKey.space): () {
        if (!typing()) p.togglePlay();
      },
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause): p.togglePlay,
      const SingleActivator(LogicalKeyboardKey.arrowRight, control: true): p.next,
      const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): p.previous,
      const SingleActivator(LogicalKeyboardKey.arrowUp, control: true): () => p.setVolume(p.volume + 0.05),
      const SingleActivator(LogicalKeyboardKey.arrowDown, control: true): () => p.setVolume(p.volume - 0.05),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _select(2),
      const SingleActivator(LogicalKeyboardKey.keyL, control: true): () {
        final t = p.current;
        if (t != null) p.library.toggleFavorite(t);
      },
      const SingleActivator(LogicalKeyboardKey.keyS, control: true): p.toggleShuffle,
      const SingleActivator(LogicalKeyboardKey.keyR, control: true): p.cycleRepeat,
      const SingleActivator(LogicalKeyboardKey.keyM, control: true, shift: true): () => WindowService.instance.toggleMini(opacity: s.miniPlayerOpacity),
      const SingleActivator(LogicalKeyboardKey.keyP, control: true): () => openNowPlaying(context),
    };
  }

  @override
  Widget build(BuildContext context) {
    final mini = context.watch<WindowService>().isMini;
    if (mini) return CallbackShortcuts(bindings: _shortcuts(), child: const Focus(autofocus: true, child: MiniWindow()));

    final desktop = isDesktopLayout(context);
    final dest = _destinations(context, phone: !desktop && _phone);
    if (_tab >= dest.length) _tab = 0;
    Widget body;
    if (desktop) {
      body = Scaffold(
        body: Column(children: [
          const ImportBanner(),
          Expanded(
            child: Row(children: [
              NavigationRail(
                extended: MediaQuery.sizeOf(context).width >= 1100,
                minExtendedWidth: 220,
                selectedIndex: _tab,
                onDestinationSelected: _select,
                leading: Padding(padding: const EdgeInsets.fromLTRB(8, 20, 8, 20), child: FloLogo(size: 26, color: Theme.of(context).colorScheme.primary)),
                destinations: [for (final d in dest) NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3))],
              ),
              Expanded(child: _content()),
            ]),
          ),
          const DesktopPlayerBar(),
        ]),
      );
    } else {
      body = Scaffold(
        extendBody: true,
        body: Column(children: [const ImportBanner(), Expanded(child: _content())]),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          // Mini-lecteur sur tous les onglets : ce qui joue est toujours visible.
          const MiniPlayer(),
          _GlassDock(selected: _tab, onSelect: _select, items: dest),
        ]),
      );
    }

    // Android : le bouton Retour revient en arrière dans l'onglet, puis à
    // l'accueil, avant de quitter (la musique continue).
    if (Platform.isAndroid) {
      body = PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          final nav = _navigators[_tab].currentState;
          if (nav != null && nav.canPop()) {
            nav.pop();
          } else if (_tab != 0) {
            _select(0);
          } else {
            SystemNavigator.pop();
          }
        },
        child: body,
      );
    }

    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      body = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (d) {
          setState(() => _dragging = false);
          importDropped(context, d.files.map((f) => f.path).toList());
        },
        child: Stack(children: [
          body,
          if (_dragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.18),
                  alignment: Alignment.center,
                  child: Glass(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.file_download_rounded, size: 48),
                      const SizedBox(height: 12),
                      Text(context.tr('Dépose ta musique ici', 'Drop your music here'), style: Theme.of(context).textTheme.titleLarge),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
    }

    return CallbackShortcuts(bindings: _shortcuts(), child: Focus(autofocus: true, child: body));
  }
}

/// Barre d'onglets en verre sur toute la largeur : deux onglets, la pochette
/// en cours au centre (ouvre le lecteur), deux onglets.
class _GlassDock extends StatelessWidget {
  const _GlassDock({required this.selected, required this.onSelect, required this.items});
  final int selected;
  final ValueChanged<int> onSelect;
  final List<(IconData, IconData, String)> items;

  Widget _tab(BuildContext context, int i) {
    final scheme = Theme.of(context).colorScheme;
    final active = i == selected;
    final color = active ? scheme.primary : scheme.onSurfaceVariant;
    return Expanded(
      child: Semantics(
        selected: active,
        button: true,
        label: items[i].$3,
        excludeSemantics: true,
        child: InkResponse(
          onTap: () => onSelect(i),
          radius: 28,
          highlightShape: BoxShape.rectangle,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(active ? items[i].$2 : items[i].$1, color: color, size: 24),
            const SizedBox(height: 2),
            Text(
              items[i].$3,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: 10.5, fontWeight: active ? FontWeight.w600 : FontWeight.w500, color: color),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerController, Track?>((p) => p.current);
    final playing = context.select<PlayerController, bool>((p) => p.playing);
    final scheme = Theme.of(context).colorScheme;
    // Quatre onglets : deux de chaque côté. Cinq : Accueil, Bibliothèque,
    // Recherche | pochette | Reconnaître, Réglages.
    final left = items.length > 4 ? const [0, 1, 2] : const [0, 1];
    final right = items.length > 4 ? const [4, 3] : const [2, 3];
    return Glass(
      radius: 0,
      border: false,
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant, width: 0.5))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Row(children: [
              for (final i in left) _tab(context, i),
              Semantics(
                button: true,
                label: track == null ? context.tr('Tout lire', 'Play all') : context.tr('Ouvrir le lecteur', 'Open player'),
                child: GestureDetector(
                  onTap: () {
                    if (track == null) {
                      context.read<PlayerController>().play();
                    } else {
                      openNowPlaying(context);
                    }
                  },
                  onLongPress: track == null ? null : () => context.read<PlayerController>().togglePlay(),
                  child: Container(
                    width: 44,
                    height: 44,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(FloRadius.sm + 1),
                      border: Border.all(color: playing ? scheme.primary : scheme.outlineVariant, width: playing ? 1.5 : 0.5),
                    ),
                    padding: const EdgeInsets.all(1.5),
                    child: track == null
                        ? DecoratedBox(
                            decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(FloRadius.sm)),
                            child: Icon(Icons.play_arrow_rounded, color: scheme.primary),
                          )
                        : Artwork(artwork: track.artwork, size: 40, radius: FloRadius.sm, seed: track.album + track.title),
                  ),
                ),
              ),
              for (final i in right) _tab(context, i),
            ]),
          ),
        ),
      ),
    );
  }
}
