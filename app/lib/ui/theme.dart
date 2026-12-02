import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import '../core/palette.dart';
import '../core/settings.dart';
import '../player/player_controller.dart';
import 'widgets/backdrop.dart';

/// Couleurs de FLŌ : neutres (noir, gris, blanc) et un seul accent.
class FloColors {
  /// Accent : rose-rouge, utilisé avec parcimonie (bouton principal, sélection).
  static const accent = Color(0xFFFF3D5E);
  static const night = Color(0xFF0A0A0B);
  static const day = Color(0xFFF5F5F7);
  static const indigo = Color(0xFF5B7CFA);
  static const coral = Color(0xFFFF6F61);
  static const amber = Color(0xFFFFB547);
  static const mist = Color(0xFFE8ECFF);
}

/// Rayons : petits et réguliers (pas de pastilles partout).
class FloRadius {
  /// Pochettes dans les listes.
  static const xs = 4.0;

  /// Pochettes en grille, petites cartes.
  static const sm = 6.0;

  /// Boutons, champs, cartes.
  static const md = 10.0;

  /// Feuilles, dialogues, barres flottantes.
  static const lg = 14.0;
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
  static const radius = FloRadius.md;

  static bool isGlass(Settings s) => s.themeMode == FloThemeMode.glass;

  static Brightness brightness(Settings s, Brightness platform) => switch (s.themeMode) {
        FloThemeMode.light => Brightness.light,
        FloThemeMode.system => platform,
        _ => Brightness.dark,
      };

  /// Accent : fixe, ou tiré de la pochette en mode adaptatif.
  static Color accent(Settings s, AdaptiveTheme adaptive) => s.themeMode == FloThemeMode.adaptive
      ? Color.lerp(FloColors.accent, adaptive.accent, s.colorIntensity)!
      : FloColors.accent;

  static ThemeData build({required Settings settings, required AdaptiveTheme adaptive, required Brightness platform}) {
    final b = brightness(settings, platform);
    final dark = b == Brightness.dark;
    final mode = settings.themeMode;
    final accent = FloTheme.accent(settings, adaptive);
    // Gris neutres façon iOS : fonds, surfaces groupées, textes secondaires.
    final surface = mode == FloThemeMode.oled ? Colors.black : (dark ? FloColors.night : Colors.white);
    final on = dark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1C1E);
    final secondary = dark ? const Color(0xFF98989F) : const Color(0xFF6C6C70);
    final c1 = dark ? const Color(0xFF161618) : const Color(0xFFF2F2F7);
    final c2 = dark ? const Color(0xFF1C1C1E) : const Color(0xFFEBEBF0);
    final c3 = dark ? const Color(0xFF2C2C2E) : const Color(0xFFE3E3E8);
    final c4 = dark ? const Color(0xFF3A3A3C) : const Color(0xFFD8D8DE);
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.neutral).copyWith(
      primary: accent,
      onPrimary: Colors.white,
      primaryContainer: accent.withValues(alpha: dark ? 0.22 : 0.14),
      onPrimaryContainer: on,
      secondary: secondary,
      // Bouton tonal : gris, texte et icône en accent.
      secondaryContainer: dark ? c3 : c2,
      onSecondaryContainer: accent,
      tertiary: accent,
      surface: surface,
      onSurface: on,
      onSurfaceVariant: secondary,
      surfaceContainerLowest: surface,
      surfaceContainerLow: c1,
      surfaceContainer: c2,
      surfaceContainerHigh: c3,
      surfaceContainerHighest: c4,
      surfaceTint: Colors.transparent,
      outline: on.withValues(alpha: 0.22),
      outlineVariant: on.withValues(alpha: 0.10),
      inverseSurface: on,
      onInverseSurface: surface,
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: b);
    final text = base.textTheme.apply(
      fontFamily: Platform.isWindows ? 'Segoe UI Variable Display' : null,
      bodyColor: on,
      displayColor: on,
    );
    // Verre discret : remplissage gris translucide et filet fin, pas d'ombre.
    final fill = (dark ? Colors.white : Colors.black).withValues(alpha: dark ? 0.06 : 0.04);
    final hairline = BorderSide(color: scheme.outlineVariant, width: 0.5);
    RoundedRectangleBorder rounded(double r) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
    const transitions = PageTransitionsTheme(builders: {
      TargetPlatform.iOS: BackdropPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
      TargetPlatform.macOS: BackdropPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
      TargetPlatform.windows: BackdropPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
      TargetPlatform.linux: BackdropPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
      TargetPlatform.android: BackdropPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
    });
    final buttonText = WidgetStatePropertyAll(text.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15));
    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: surface,
      splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.8),
        // Grands titres de page (« Bibliothèque ») : gras, serrés, sans excès.
        headlineMedium: text.headlineMedium?.copyWith(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.7, height: 1.1),
        headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
        titleLarge: text.titleLarge?.copyWith(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.3),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
        titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600, fontSize: 14.5, letterSpacing: -0.1),
        bodySmall: text.bodySmall?.copyWith(color: secondary, fontSize: 12.5),
        labelSmall: text.labelSmall?.copyWith(color: secondary),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        foregroundColor: on,
        titleTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 17),
        iconTheme: IconThemeData(color: accent),
        actionsIconTheme: IconThemeData(color: on.withValues(alpha: 0.9)),
      ),
      iconTheme: IconThemeData(color: on),
      cardTheme: CardThemeData(elevation: 0, color: fill, margin: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FloRadius.md), side: hairline)),
      chipTheme: ChipThemeData(
        backgroundColor: fill,
        selectedColor: accent.withValues(alpha: dark ? 0.24 : 0.14),
        side: hairline,
        shape: rounded(8),
        showCheckmark: false,
        labelStyle: TextStyle(color: on, fontWeight: FontWeight.w500),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: fill,
        indicatorShape: rounded(8),
        selectedIconTheme: IconThemeData(color: accent),
        unselectedIconTheme: IconThemeData(color: on.withValues(alpha: 0.6)),
        selectedLabelTextStyle: TextStyle(color: on, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: TextStyle(color: on.withValues(alpha: 0.75)),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        indicatorColor: accent,
        labelColor: on,
        unselectedLabelColor: secondary,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 0.5, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: (dark ? c2 : Colors.white).withValues(alpha: 0.97),
        dragHandleColor: on.withValues(alpha: 0.25),
        dragHandleSize: const Size(36, 5),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(FloRadius.lg))),
      ),
      dialogTheme: DialogThemeData(backgroundColor: (dark ? c2 : Colors.white).withValues(alpha: 0.98), shape: rounded(FloRadius.lg)),
      popupMenuTheme: PopupMenuThemeData(color: (dark ? c3 : Colors.white).withValues(alpha: 0.98), shape: rounded(FloRadius.md)),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: rounded(FloRadius.md), backgroundColor: dark ? c3 : on, contentTextStyle: TextStyle(color: dark ? on : surface)),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(dark ? c2 : c1),
        elevation: const WidgetStatePropertyAll(0),
        shape: WidgetStatePropertyAll(rounded(FloRadius.md)),
        side: const WidgetStatePropertyAll(BorderSide.none),
        hintStyle: WidgetStatePropertyAll(TextStyle(color: secondary)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? c2 : c1,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(FloRadius.md), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(FloRadius.md), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(FloRadius.md), borderSide: BorderSide(color: accent, width: 1.2)),
      ),
      // Boutons : rectangles aux coins doux. Le bouton principal porte l'accent ;
      // le bouton tonal est gris avec le texte en accent (Lecture / Aléatoire).
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(rounded(FloRadius.md)),
          minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(rounded(FloRadius.md)),
          minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
          textStyle: buttonText,
          side: WidgetStatePropertyAll(hairline.copyWith(color: scheme.outline)),
          foregroundColor: WidgetStatePropertyAll(on),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(shape: WidgetStatePropertyAll(rounded(8)), foregroundColor: WidgetStatePropertyAll(accent), textStyle: buttonText),
      ),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(shape: WidgetStatePropertyAll(rounded(8)))),
      segmentedButtonTheme: SegmentedButtonThemeData(style: ButtonStyle(shape: WidgetStatePropertyAll(rounded(8)))),
      floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: accent, foregroundColor: Colors.white, shape: rounded(FloRadius.lg)),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent, linearTrackColor: on.withValues(alpha: 0.12)),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? accent : c4),
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        iconColor: on.withValues(alpha: 0.8),
        subtitleTextStyle: text.bodySmall?.copyWith(color: secondary, fontSize: 13),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        activeTrackColor: on,
        inactiveTrackColor: on.withValues(alpha: 0.15),
        thumbColor: on,
        valueIndicatorColor: dark ? c4 : on,
      ),
      pageTransitionsTheme: transitions,
      visualDensity: defaultTargetPlatform == TargetPlatform.windows ? VisualDensity.compact : VisualDensity.standard,
    );
  }
}
