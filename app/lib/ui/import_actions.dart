import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/importer.dart';
import '../core/library.dart';
import 'i18n.dart';
import 'widgets/common.dart';

/// Sélection de fichiers audio/vidéo. Sur iOS, les fichiers choisis sont
/// des copies temporaires : ils sont toujours copiés dans la bibliothèque.
Future<void> importFiles(BuildContext context) async {
  final library = context.read<Library>();
  final files = await FilePicker.pickFiles(
    dialogTitle: context.tr('Importer de la musique', 'Import music'),
    type: FileType.any,
  );
  if (!context.mounted) return;
  final paths = files.map((f) => f.path).whereType<String>().where(isSupportedMedia).toList();
  if (paths.isEmpty) {
    if (files.isNotEmpty) {
      showSnack(context, context.tr('Aucun fichier audio reconnu', 'No supported audio file'));
    }
    return;
  }
  await _run(context, library.importPaths(paths, forceCopy: Platform.isIOS));
}

/// Windows : ajoute un dossier suivi (réanalysé à chaque lancement).
Future<void> importFolder(BuildContext context) async {
  final library = context.read<Library>();
  // Windows : un chemin de dossier classique est nécessaire pour le suivre.
  // ignore: deprecated_member_use
  final dir = await FilePicker.getDirectoryPath(dialogTitle: context.tr('Choisir un dossier de musique', 'Choose a music folder'));
  if (dir == null || !context.mounted) return;
  await _run(context, library.addWatchedFolder(dir).then((_) => library.importProgress ?? ImportProgress(total: 0)));
}

/// Glisser-déposer (Windows).
Future<void> importDropped(BuildContext context, List<String> paths) async {
  final library = context.read<Library>();
  await _run(context, library.importPaths(paths));
}

Future<void> rescanLibrary(BuildContext context) async {
  final library = context.read<Library>();
  final p = await library.rescan();
  if (!context.mounted) return;
  if (p == null) {
    showSnack(context, context.tr('Bibliothèque à jour', 'Library is up to date'));
  } else {
    _report(context, p);
  }
}

Future<void> _run(BuildContext context, Future<ImportProgress> job) async {
  final p = await job;
  if (context.mounted) _report(context, p);
}

void _report(BuildContext context, ImportProgress p) {
  final parts = [
    context.tr('${p.added} ajouté(s)', '${p.added} added'),
    if (p.skipped > 0) context.tr('${p.skipped} déjà présent(s)', '${p.skipped} already there'),
    if (p.failures.isNotEmpty) context.tr('${p.failures.length} échec(s)', '${p.failures.length} failed'),
  ];
  showSnack(context, parts.join(' · '),
      action: p.failures.isEmpty ? null : context.tr('Détails', 'Details'),
      onAction: () => showDialog<void>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text(context.tr('Fichiers non importés', 'Files not imported')),
              content: SizedBox(width: 420, child: ListView(shrinkWrap: true, children: [for (final f in p.failures) Text(f)])),
              actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
            ),
          ));
}

/// Bandeau de progression d'import, affiché en haut du contenu.
class ImportBanner extends StatelessWidget {
  const ImportBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<Library>().importProgress;
    if (p == null || p.finished) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(context.tr('Import en cours… ${p.done}/${p.total}', 'Importing… ${p.done}/${p.total}')),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: p.fraction, borderRadius: BorderRadius.circular(4)),
              ]),
            ),
            TextButton(onPressed: () => p.cancelled = true, child: Text(context.tr('Arrêter', 'Stop'))),
          ]),
        ),
      ),
    );
  }
}
