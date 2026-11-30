import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/settings.dart';
import '../theme.dart';

/// Pochette avec repli dégradé + initiale quand le fichier n'en a pas.
class Artwork extends StatelessWidget {
  const Artwork({super.key, required this.artwork, this.size, this.radius = 12, this.seed = '', this.icon = Icons.music_note_rounded, this.fill = false});

  final String? artwork;
  final double? size;
  final double radius;
  final String seed;
  final IconData icon;

  /// Remplit tout l'espace disponible (lecteur plein écran) au lieu d'un carré.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final path = context.read<Library>().paths.artworkFile(artwork);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget child;
    if (path != null) {
      child = Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: size != null ? (size! * dpr).round() : (fill ? (MediaQuery.sizeOf(context).longestSide * dpr).round() : null),
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    } else {
      child = _placeholder(context);
    }
    if (fill) return SizedBox.expand(child: child);
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: AspectRatio(aspectRatio: 1, child: child)),
    );
  }

  Widget _placeholder(BuildContext context) {
    const palettes = [
      [FloColors.indigo, Color(0xFF1A1F3A)],
      [FloColors.coral, Color(0xFF3A1A2A)],
      [FloColors.amber, Color(0xFF3A2A12)],
      [Color(0xFF3DD6C6), Color(0xFF102A30)],
      [Color(0xFFB57CFA), Color(0xFF241A3A)],
    ];
    final c = palettes[seed.hashCode.abs() % palettes.length];
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: c, begin: Alignment.topLeft, end: Alignment.bottomRight)),
      child: LayoutBuilder(
        builder: (context, box) => Center(
          child: Icon(icon, color: Colors.white.withValues(alpha: 0.85), size: box.maxWidth.isFinite ? box.maxWidth * 0.4 : 24),
        ),
      ),
    );
  }
}

/// Surface « liquid glass » : flou, teinte claire translucide, filet lumineux.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = FloTheme.radius, this.padding, this.opacity = 1, this.color});

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  /// Intensité de la teinte (0..1).
  final double opacity;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final blur = 30 * s.blurIntensity;
    final tint = color ?? (dark ? Colors.white : Colors.white);
    final solid = blur <= 0;
    final a = dark ? (solid ? 0.12 : 0.10) : (solid ? 0.9 : 0.6);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: solid && dark ? Theme.of(context).colorScheme.surfaceContainerHigh : null,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint.withValues(alpha: a * opacity * 1.4), tint.withValues(alpha: a * opacity * 0.6)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.14 : 0.5), width: 0.8),
      ),
      // Les ListTile et effets d'encre se peignent sur ce Material transparent.
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (solid) return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: box),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 12, 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action, this.onAction});
  final IconData icon;
  final String title;
  final String? message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: t.colorScheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: 40, color: t.colorScheme.onPrimaryContainer),
            ),
            const SizedBox(height: 20),
            Text(title, style: t.textTheme.titleLarge, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(message!, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
            ],
            if (action != null) ...[
              const SizedBox(height: 20),
              FilledButton.icon(onPressed: onAction, icon: const Icon(Icons.add_rounded), label: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Logo typographique FLŌ.
class FloLogo extends StatelessWidget {
  const FloLogo({super.key, this.size = 28, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurface;
    return Text(
      'FLŌ',
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, letterSpacing: size * 0.12, color: c, height: 1),
    );
  }
}

bool isDesktopLayout(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

Future<String?> promptText(BuildContext context, {required String title, String initial = '', String? hint, required String ok}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(ok)),
      ],
    ),
  );
}

void showSnack(BuildContext context, String message, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {}),
    ));
}
