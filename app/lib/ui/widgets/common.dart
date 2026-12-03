import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/accounts_service.dart';
import '../../core/library.dart';
import '../../core/paths.dart';
import '../../core/settings.dart';
import '../theme.dart';

/// Photo de profil d'un compte, ronde : fichier gardé sur l'appareil ou
/// lien ; icône si aucune photo n'est lisible.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.avatar, this.radius = 20, this.icon = Icons.account_circle_rounded});

  final String? avatar;
  final double radius;
  final IconData icon;

  static ImageProvider? image(String? avatar, FloPaths paths) {
    if (avatar == null || avatar.isEmpty) return null;
    if (avatar.startsWith('http')) return NetworkImage(avatar);
    final f = AccountsService.avatarFileIn(paths, avatar);
    return f == null ? null : FileImage(f);
  }

  @override
  Widget build(BuildContext context) {
    final img = image(avatar, context.read<Library>().paths);
    return CircleAvatar(
      radius: radius,
      backgroundImage: img,
      onBackgroundImageError: img == null ? null : (_, _) {},
      child: img == null ? Icon(icon, size: radius) : null,
    );
  }
}

/// Pochette avec repli dégradé + initiale quand le fichier n'en a pas.
class Artwork extends StatelessWidget {
  const Artwork({super.key, required this.artwork, this.size, this.radius = FloRadius.sm, this.seed = '', this.icon = Icons.music_note_rounded, this.fill = false});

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

/// Surface « liquid glass » discrète : matière floutée et translucide,
/// filet fin, coins doux (barres flottantes, mini-lecteur, panneaux).
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = FloTheme.radius, this.padding, this.opacity = 1, this.color, this.border = true});

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  /// Intensité de la matière (0..1).
  final double opacity;
  final Color? color;

  /// Filet fin autour de la surface.
  final bool border;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final blur = 28 * s.blurIntensity;
    final solid = blur <= 0;
    final base = color ?? (dark ? const Color(0xFF1E1E20) : const Color(0xFFF9F9FB));
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius == 0 ? null : BorderRadius.circular(radius),
        color: base.withValues(alpha: (solid ? 1.0 : (dark ? 0.78 : 0.8)) * opacity),
        border: border ? Border.all(color: (dark ? Colors.white : Colors.black).withValues(alpha: dark ? 0.10 : 0.08), width: 0.5) : null,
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
    // Défilable : reste lisible dans une petite hauteur (paysage, fenêtre basse).
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: t.colorScheme.onSurfaceVariant.withValues(alpha: 0.7)),
            const SizedBox(height: 16),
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

/// Grille de pochettes : colonnes selon la largeur [width] disponible, et
/// hauteur des cases = pochette carrée + [lines] lignes de texte à la taille
/// de texte choisie (aucun débordement, quel que soit l'écran).
SliverGridDelegate coverGridDelegate(
  BuildContext context,
  double width, {
  double maxTile = 200,
  int minColumns = 2,
  double spacing = 14,
  double runSpacing = 18,
  int lines = 2,
}) {
  final w = width <= 0 ? maxTile : width;
  final count = ((w + spacing) / (maxTile + spacing)).ceil();
  final cols = count < minColumns ? minColumns : count;
  final tile = (w - spacing * (cols - 1)) / cols;
  final scale = MediaQuery.textScalerOf(context).scale(1);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: cols,
    crossAxisSpacing: spacing,
    mainAxisSpacing: runSpacing,
    mainAxisExtent: tile + 8 + 21.0 * lines * scale + 2,
  );
}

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
