import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:path/path.dart' as p;

import '../core/importer.dart';
import '../core/library.dart';
import '../core/import_kind.dart';
import '../core/storage.dart';
import 'backup_actions.dart';
import 'i18n.dart';
import 'screens/smart_import_screen.dart';
import 'widgets/common.dart';
import '../core/device.dart';

/// Sélection de fichiers audio/vidéo. Sur iOS, les fichiers choisis sont
/// des copies temporaires : ils sont toujours copiés dans la bibliothèque.
///
/// Tout type de fichier est accepté : un export TikTok (ZIP, JSON), une
/// sauvegarde FLŌ ou un ZIP de musique est reconnu et va au bon endroit.
Future<void> importFiles(BuildContext context) async {
  final files = await FilePicker.pickFiles(
    dialogTitle: context.tr('Importer de la musique', 'Import music'),
    type: FileType.any,
  );
  if (!context.mounted) return;
  await importAnyFiles(context, files.map((f) => f.path).whereType<String>().toList());
}

/// Fichiers choisis ou reçus (« Ouvrir avec FLŌ ») : chacun va au bon endroit.
/// - audio, vidéo → bibliothèque ;
/// - export TikTok ou Instagram (ZIP, JSON, TXT) → sons favoris, liens ;
/// - sauvegarde FLŌ (.flo) → restauration ;
/// - ZIP de musique → titres extraits puis importés.
Future<void> importAnyFiles(BuildContext context, List<String> paths) async {
  final library = context.read<Library>();
  final media = <String>[];
  var unknown = 0;
  for (final path in paths) {
    if (!context.mounted) return;
    switch (classifyImport(path)) {
      case ImportKind.media:
        media.add(path);
      case ImportKind.backup:
        await restoreBackupFile(context, path);
      case ImportKind.socialExport:
        await importSocialExportFile(context, path);
      case ImportKind.musicZip:
        final dir = p.join(library.paths.support.path, 'zip-${DateTime.now().millisecondsSinceEpoch}');
        media.addAll(extractMediaFromZip(path, dir));
      case ImportKind.unknown:
        unknown++;
    }
  }
  if (!context.mounted) return;
  if (media.isNotEmpty) {
    await importWithEstimate(context, media, forceCopy: isPhone || media.any((m) => m.startsWith(library.paths.support.path)));
  } else if (unknown > 0) {
    showSnack(context, context.tr('Ni musique ni export TikTok dans ce fichier', 'Neither music nor a TikTok export in this file'));
  }
}

/// Affiche l'espace nécessaire avant d'importer, et bloque au-delà de la
/// limite réglée ou de l'espace libre de l'appareil.
Future<void> importWithEstimate(BuildContext context, List<String> inputs, {bool forceCopy = false}) async {
  final library = context.read<Library>();
  final plan = await library.planImport(inputs, forceCopy: forceCopy);
  if (!context.mounted) return;
  if (plan.files.isEmpty) {
    showSnack(context, plan.alreadyKnown > 0
        ? context.tr('Déjà dans ta bibliothèque', 'Already in your library')
        : context.tr('Aucun fichier audio reconnu', 'No supported audio file'));
    return;
  }
  final chosen = plan.bytesToCopy == 0 ? plan.files : await confirmImportPlan(context, plan);
  if (chosen == null || chosen.isEmpty || !context.mounted) return;
  await _run(context, library.importPaths(chosen, forceCopy: forceCopy));
}

/// Fenêtre d'estimation : retourne les fichiers à importer, ou null si annulé.
Future<List<String>?> confirmImportPlan(BuildContext context, ImportPlan plan) {
  final t = Theme.of(context);
  final verdict = plan.verdict;
  final fitting = plan.fitting();
  final fittingBytes = fitting.fold<int>(0, (a, f) => a + (plan.toCopy[f] ?? 0));
  final limit = plan.limitBytes;
  final after = plan.libraryUsed + plan.bytesToCopy;
  return showDialog<List<String>>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Importer ${plan.files.length} titre(s) ?', 'Import ${plan.files.length} track(s)?')),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          _row(context, context.tr('Espace nécessaire', 'Space needed'), formatBytes(plan.bytesToCopy), bold: true),
          if (plan.alreadyKnown > 0)
            _row(context, context.tr('Déjà présents (ignorés)', 'Already there (skipped)'), '${plan.alreadyKnown}'),
          const SizedBox(height: 12),
          if (limit != null) ...[
            Text(context.tr('Musique FLŌ après import', 'FLŌ music after import'), style: t.textTheme.labelMedium),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: (after / limit).clamp(0.0, 1.0),
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: after > limit ? t.colorScheme.error : null,
            ),
            const SizedBox(height: 4),
            Text('${formatBytes(after)} / ${formatBytes(limit)}', style: t.textTheme.bodySmall),
            const SizedBox(height: 8),
          ],
          if (plan.deviceFree != null)
            _row(context, context.tr('Libre sur l\'appareil', 'Free on device'), formatBytes(plan.deviceFree!)),
          if (verdict != StorageVerdict.ok) ...[
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.warning_amber_rounded, color: t.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  verdict == StorageVerdict.overDevice
                      ? context.tr('Pas assez de place sur l\'appareil : FLŌ garde toujours au moins 1 Go libre.',
                          'Not enough space on the device: FLŌ always keeps at least 1 GB free.')
                      : context.tr('Cela dépasse ta limite de ${formatBytes(limit ?? 0)}. Augmente-la dans Réglages › Bibliothèque et stockage, ou importe seulement ce qui tient.',
                          'This exceeds your ${formatBytes(limit ?? 0)} limit. Raise it in Settings › Library & storage, or import only what fits.'),
                  style: TextStyle(color: t.colorScheme.error),
                ),
              ),
            ]),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('Annuler', 'Cancel'))),
        if (verdict == StorageVerdict.ok)
          FilledButton(onPressed: () => Navigator.pop(d, plan.files), child: Text(context.tr('Importer', 'Import')))
        else if (fitting.isNotEmpty)
          FilledButton(
            onPressed: () => Navigator.pop(d, fitting),
            child: Text(context.tr('Importer ce qui tient (${fitting.length}, ${formatBytes(fittingBytes)})',
                'Import what fits (${fitting.length}, ${formatBytes(fittingBytes)})')),
          ),
      ],
    ),
  );
}

Widget _row(BuildContext context, String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(child: Text(label)),
        Text(value, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
      ]),
    );

/// Windows : ajoute un dossier suivi (réanalysé à chaque lancement).
Future<void> importFolder(BuildContext context) async {
  final library = context.read<Library>();
  // Windows : un chemin de dossier classique est nécessaire pour le suivre.
  // ignore: deprecated_member_use
  final dir = await FilePicker.getDirectoryPath(dialogTitle: context.tr('Choisir un dossier de musique', 'Choose a music folder'));
  if (dir == null || !context.mounted) return;
  await _run(context, library.addWatchedFolder(dir).then((_) => library.importProgress ?? ImportProgress(total: 0)));
}

/// Windows : suit le dossier Musique de l'utilisateur (fichiers non protégés
/// déjà présents : rien n'est copié ni retéléchargé).
Future<void> importWindowsMusicFolder(BuildContext context) async {
  final library = context.read<Library>();
  final home = Platform.environment['USERPROFILE'];
  if (home == null) return;
  final dir = '$home\\Music';
  if (!Directory(dir).existsSync()) {
    showSnack(context, context.tr('Dossier Musique introuvable', 'Music folder not found'));
    return;
  }
  await _run(context, library.addWatchedFolder(dir).then((_) => library.importProgress ?? ImportProgress(total: 0)));
}

/// Glisser-déposer (Windows).
Future<void> importDropped(BuildContext context, List<String> paths) => importWithEstimate(context, paths);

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
    if (p.linkedFinds > 0) context.tr('${p.linkedFinds} lien(s) « À trouver » retrouvé(s)', '${p.linkedFinds} “To find” link(s) matched'),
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
