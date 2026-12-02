import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import '../core/palette.dart';
import '../core/settings.dart';
import '../player/player_controller.dart';
import 'widgets/backdrop.dart';

/// Couleurs de la marque FLŌ.
class FloColors {
  static const night = Color(0xFF0B0E1A);
  static const indigo = Color(0xFF5B7CFA);
  static const coral = Color(0xFFFF6F61);
  static const amber = Color(0xFFFFB547);
  static const mist = Color(0xFFE8ECFF);
}

/// Thème adaptatif : extrait la palette de la pochette en cours.
class AdaptiveTheme extends ChangeNotifier {
  AdaptiveTheme(this.player, this.settings) {
    player.addListener(_onPlayer);
    _onPlayer();
  }

  final PlayerController player;
  final Settings settings;
  String? _artwork;
  PaletteResult palette = const PaletteResult(0xFF1A1F3A, 0xFF5B7CFA, true);
  final _cache = <String, PaletteResult>{};

  Color get accent => Color(palette.vibrant);
  Color get dominant => Color(palette.dominant);

  void _onPlayer() {
    final art = player.current?.artwork;
    if (art == _artwork) return;
    _artwork = art;
    if (art == null) {
      palette = const PaletteResult(0xFF1A1F3A, 0xFF5B7CFA, true);
      notifyListeners();
      return;
    }
    final cached = _cache[art];
    if (cached != null) {
      palette = cached;
      notifyListeners();
      return;
    }
    _extract(art);
  }

  Future<void> _extract(String art) async {
    final path = player.library.paths.artworkFile(art);
    if (path == null) return;
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32, targetHeight: 32);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      if (data == null) return;
      final result = Palette.fromRgba(data.buffer.asUint8List());
      _cache[art] = result;
      if (_artwork == art) {
        palette = result;
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    player.removeListener(_onPlayer);
    super.dispose();
  }
}

class FloTheme {
  static const radius = 18.0;

  static bool isGlass(Settings s) => s.themeMode == FloThemeMode.glass;

  static Brightness brightness(Settings s, Brightness platform) => switch (s.themeMode) {
        FloThemeMode.light => Brightness.light,
        FloThemeMode.system => platform,
        _ => Brightness.dark,
      };

  static ThemeData build({required Settings settings, required AdaptiveTheme adaptive, required Brightness platform}) {
    final b = brightness(settings, platform);
    final mode = settings.themeMode;
    final adaptiveSeed = Color.lerp(FloColors.indigo, adaptive.accent, settings.colorIntensity)!;
    final seed = switch (mode) {
      FloThemeMode.adaptive || FloThemeMode.glass => adaptiveSeed,
      _ => FloColors.indigo,
    };
    var scheme = ColorScheme.fromSeed(seedColor: seed, brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.vibrant);
    if (mode == FloThemeMode.oled) {
      scheme = scheme.copyWith(surface: Colors.black, surfaceContainerLowest: Colors.black, surfaceContainerLow: const Color(0xFF080808));
    } else if (b == Brightness.dark) {
      scheme = scheme.copyWith(surface: Color.lerp(FloColors.night, seed, 0.06));
    }
    final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: b);
    final text = base.textTheme.apply(fontFamily: Platform.isWindows ? 'Segoe UI Variable Display' : null);
    // Liquid glass : surfaces translucides teintées, filets lumineux, pas d'ombres.
    final glassFill = b == Brightness.dark ? Colors.white.withValues(alpha: 0.07) : Colors.white.withValues(alpha: 0.55);
    final hairline = BorderSide(color: (b == Brightness.dark ? Colors.white : Colors.black).withValues(alpha: 0.08));
    const transitions = PageTransitionsTheme(builders: {
      TargetPlatform.iOS: BackdropPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
      TargetPlatform.macOS: BackdropPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
      TargetPlatform.windows: BackdropPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
      TargetPlatform.linux: BackdropPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
      TargetPlatform.android: BackdropPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
    });
    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: scheme.surface,
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -1),
        headlineMedium: text.headlineMedium?.copyWith(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: -1.2, height: 1.05),
        headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        foregroundColor: scheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: glassFill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: hairline),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: glassFill,
        side: hairline,
        shape: const StadiumBorder(),
        labelStyle: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w500),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: glassFill,
        selectedIconTheme: IconThemeData(color: scheme.onSurface),
        unselectedIconTheme: IconThemeData(color: scheme.onSurface.withValues(alpha: 0.5)),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        labelColor: scheme.onSurface,
        unselectedLabelColor: scheme.onSurface.withValues(alpha: 0.5),
        labelStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
      dividerTheme: DividerThemeData(color: hairline.color, thickness: 0.5, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface.withValues(alpha: 0.94),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dialogTheme: DialogThemeData(backgroundColor: scheme.surface.withValues(alpha: 0.96), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))),
      popupMenuTheme: PopupMenuThemeData(color: scheme.surface.withValues(alpha: 0.96), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(glassFill),
        elevation: const WidgetStatePropertyAll(0),
        side: WidgetStatePropertyAll(hairline),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: const StadiumBorder())),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 20)),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5, elevation: 0),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        activeTrackColor: scheme.onSurface,
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.15),
        thumbColor: scheme.onSurface,
      ),
      pageTransitionsTheme: transitions,
      visualDensity: defaultTargetPlatform == TargetPlatform.windows ? VisualDensity.compact : VisualDensity.standard,
    );
  }
}
