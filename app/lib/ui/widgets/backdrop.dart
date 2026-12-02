import 'dart:io';
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/settings.dart';
import '../../player/player_controller.dart';
import '../theme.dart';

/// Fond « liquid glass » : la pochette en cours, très floutée, sous un voile.
/// Peint derrière chaque page (voir FloTheme) : les pages restent opaques
/// pendant les transitions, et les surfaces translucides laissent passer la couleur.
class Backdrop extends StatelessWidget {
  const Backdrop({super.key, required this.child, this.vivid = false});

  final Widget child;

  /// Voile plus léger (lecteur plein écran).
  final bool vivid;

  static Color base(BuildContext context, Settings s) {
    if (s.themeMode == FloThemeMode.oled) return Colors.black;
    return Theme.of(context).brightness == Brightness.dark
        ? FloColors.night
        : const Color(0xFFF3F4F9);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final art = context.select<PlayerController, String?>(
      (p) => p.current?.artwork,
    );
    final ambient =
        s.themeMode == FloThemeMode.glass ||
        s.themeMode == FloThemeMode.adaptive ||
        s.themeMode == FloThemeMode.system;
    final bg = base(context, s);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final path = art == null
        ? null
        : context.read<Library>().paths.artworkFile(art);
    final k = s.colorIntensity;

    Widget layer;
    if (!ambient || k == 0) {
      layer = const SizedBox.expand();
    } else if (path == null) {
      // Pas de pochette : deux halos discrets aux couleurs FLŌ.
      layer = DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.8, -0.9),
            radius: 1.3,
            colors: [
              FloColors.indigo.withValues(alpha: (dark ? 0.28 : 0.18) * k),
              bg.withValues(alpha: 0),
            ],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(1, 0.9),
              radius: 1.1,
              colors: [
                FloColors.coral.withValues(alpha: (dark ? 0.16 : 0.12) * k),
                bg.withValues(alpha: 0),
              ],
            ),
          ),
          child: const SizedBox.expand(),
        ),
      );
    } else {
      final veil = vivid ? (dark ? 0.38 : 0.3) : (dark ? 0.68 : 0.62);
      layer = Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: k.clamp(0.0, 1.0),
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: 60,
                sigmaY: 60,
                tileMode: TileMode.mirror,
              ),
              child: Image.file(
                File(path),
                fit: BoxFit.cover,
                // Une toute petite image suffit : le flou fait le reste, pour un coût quasi nul.
                cacheWidth: 48,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.expand(),
              ),
            ),
          ),
          ColoredBox(color: bg.withValues(alpha: veil)),
        ],
      );
    }

    return ColoredBox(
      color: bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _ScreenAnchored(
            screen: MediaQuery.sizeOf(context),
            child: RepaintBoundary(
              child: AnimatedSwitcher(
                duration: s.reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 700),
                child: KeyedSubtree(
                  key: ValueKey('$path$ambient$dark$vivid'),
                  child: layer,
                ),
              ),
            ),
          ),
          // Surface d'encre transparente pour les ListTile et effets d'appui.
          Material(type: MaterialType.transparency, child: child),
        ],
      ),
    );
  }
}

/// Enveloppe chaque page avec le fond, puis délègue l'animation.
class BackdropPageTransitionsBuilder extends PageTransitionsBuilder {
  const BackdropPageTransitionsBuilder(this.inner);
  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    Backdrop(child: child),
  );
}

/// Dessine son enfant à la taille de l'écran, aligné sur l'écran et non sur
/// le widget : deux fonds côte à côte (barre latérale + page) se raccordent.
class _ScreenAnchored extends SingleChildRenderObjectWidget {
  const _ScreenAnchored({required this.screen, super.child});
  final Size screen;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderScreenAnchored(screen);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderScreenAnchored renderObject,
  ) => renderObject.screen = screen;
}

class _RenderScreenAnchored extends RenderProxyBox {
  _RenderScreenAnchored(this._screen);
  Size _screen;
  set screen(Size v) {
    if (v == _screen) return;
    _screen = v;
    markNeedsLayout();
  }

  Offset _painted = Offset.zero;
  bool _checkScheduled = false;

  Offset _origin() {
    try {
      return localToGlobal(Offset.zero);
    } catch (_) {
      return Offset.zero;
    }
  }

  @override
  void performLayout() {
    child?.layout(
      BoxConstraints.tight(_screen.isEmpty ? constraints.biggest : _screen),
    );
    size = constraints.biggest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    _painted = _origin();
    context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (ctx, o) => ctx.paintChild(c, o - _painted),
    );
    _scheduleCheck();
  }

  /// Les animations de page déplacent ce widget sans le repeindre : après
  /// chaque image, on vérifie sa position et on se recale si elle a changé.
  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!attached) return;
      if ((_origin() - _painted).distanceSquared > 0.25) markNeedsPaint();
    });
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;
}
