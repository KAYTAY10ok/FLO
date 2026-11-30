import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/settings.dart';
import '../theme.dart';

/// Pochette avec repli dégradé + initiale quand le fichier n'en a pas.
class Artwork extends StatelessWidget {
  const Artwork({super.key, required this.artwork, this.size, this.radius = 12, this.seed = '', this.icon = Icons.music_note_rounded});

  final String? artwork;
  final double? size;
  final double radius;
  final String seed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final path = context.read<Library>().paths.artworkFile(artwork);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget child;
    if (path != null) {
      child = Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: size == null ? null : (size! * dpr).round(),
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    } else {
      child = _placeholder(context);
    }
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

/// Surface « verre » : flou + translucidité, désactivable via les réglages.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = FloTheme.radius, this.padding, this.opacity = 0.6, this.color});

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double opacity;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final scheme = Theme.of(context).colorScheme;
    final blur = 24 * s.blurIntensity;
    final bg = (color ?? scheme.surfaceContainer).withValues(alpha: blur > 0 ? opacity : 0.96);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.08)),
      ),
      // Les ListTile et effets d'encre se peignent sur ce Material transparent.
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (blur <= 0) return box;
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
