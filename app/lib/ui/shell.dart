import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/settings.dart';
import '../platform/window_service.dart';
import '../player/player_controller.dart';
import 'i18n.dart';
import 'import_actions.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'widgets/common.dart';
import 'widgets/mini_player.dart';

/// Structure principale : barre d'onglets (iPhone) ou barre latérale (Windows),
/// avec un navigateur par onglet pour garder la position de chacun.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final _navigators = List.generate(4, (_) => GlobalKey<NavigatorState>());
  final _searchFocus = FocusNode();
  bool _dragging = false;
  String? _shownError;

  late final _pages = <Widget>[
    const HomeScreen(),
    const LibraryScreen(),
    SearchScreen(focus: _searchFocus),
    const SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    context.read<PlayerController>().addListener(_onPlayer);
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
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

  List<(IconData, IconData, String)> _destinations(BuildContext context) => [
        (Icons.home_outlined, Icons.home_rounded, context.tr('Accueil', 'Home')),
        (Icons.library_music_outlined, Icons.library_music_rounded, context.tr('Bibliothèque', 'Library')),
        (Icons.search_rounded, Icons.manage_search_rounded, context.tr('Recherche', 'Search')),
        (Icons.settings_outlined, Icons.settings_rounded, context.tr('Réglages', 'Settings')),
      ];

  Widget _content() => IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < 4; i++)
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
    final dest = _destinations(context);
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
        bottomNavigationBar: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const MiniPlayer(),
            _GlassTabBar(selected: _tab, onSelect: _select, items: dest),
          ]),
        ),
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

/// Barre d'onglets flottante en verre : icônes seules, libellé sous l'onglet actif.
class _GlassTabBar extends StatelessWidget {
  const _GlassTabBar({required this.selected, required this.onSelect, required this.items});
  final int selected;
  final ValueChanged<int> onSelect;
  final List<(IconData, IconData, String)> items;

  @override
  Widget build(BuildContext context) {
    final on = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
      child: Glass(
        radius: 30,
        child: SizedBox(
          height: 60,
          child: Row(children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  label: items[i].$3,
                  child: InkResponse(
                    onTap: () => onSelect(i),
                    radius: 32,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(i == selected ? items[i].$2 : items[i].$1, color: on.withValues(alpha: i == selected ? 1 : 0.45), size: 24),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        child: i == selected
                            ? Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(items[i].$3, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: on)),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
