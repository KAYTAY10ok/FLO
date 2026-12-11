import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/backup.dart';
import '../core/library.dart';
import '../core/version.dart';
import 'i18n.dart';
import 'widgets/common.dart';
import '../core/device.dart';

/// Sauvegarde complète (.flo) : tout FLŌ dans un fichier, à garder dans
/// Fichiers (iCloud Drive, Sur mon iPhone) ou dans un dossier sur ordinateur.
Future<void> createFullBackup(BuildContext context) async {
  final library = context.read<Library>();
  final backup = Backup(library.paths);
  final all = backup.measure();
  final light = backup.measure(music: false);
  final music = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Sauvegarde complète', 'Full backup')),
      content: Text(context.tr(
          'Tout FLŌ dans un seul fichier : bibliothèque, playlists, sons TikTok, comptes connectés, réglages et pochettes. '
              'Garde-le dans Fichiers (iCloud Drive ou Sur mon iPhone), puis restaure-le dans la nouvelle installation : rien n\'est perdu.',
          'All of FLŌ in one file: library, playlists, TikTok sounds, connected accounts, settings and covers. '
              'Keep it in Files (iCloud Drive or On My iPhone), then restore it in the new install: nothing is lost.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('Annuler', 'Cancel'))),
        if (all.bytes > light.bytes)
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(context.tr('Sans la musique (${formatBytes(light.bytes)})', 'Without music (${formatBytes(light.bytes)})')),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(d, true),
          child: Text(context.tr('Tout (${formatBytes(all.bytes)})', 'Everything (${formatBytes(all.bytes)})')),
        ),
      ],
    ),
  );
  if (music == null || !context.mounted) return;
  final done = ValueNotifier<double?>(null);
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (d) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(context.tr('Sauvegarde en cours…', 'Backing up…')),
        content: ValueListenableBuilder<double?>(
          valueListenable: done,
          builder: (_, v, _) => LinearProgressIndicator(value: v),
        ),
      ),
    ),
  );
  File? file;
  try {
    final dir = Directory(p.join(library.paths.support.path, 'backups'));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    file = await backup.create(
      db: library.db,
      destDir: dir.path,
      version: floVersion,
      music: music,
      progress: (n, total) => done.value = total == 0 ? null : n / total,
    );
  } catch (e) {
    nav.pop();
    if (context.mounted) showSnack(context, context.tr('Sauvegarde impossible : $e', 'Backup failed: $e'));
    return;
  }
  nav.pop();
  if (!context.mounted) return;
  try {
    if (isPhone) {
      // « Enregistrer dans Fichiers » (ou Drive) : hors de l'app, gardé même si FLŌ est supprimée.
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path)],
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
      if (context.mounted) {
        showSnack(
            context,
            Platform.isIOS
                ? context.tr('Sauvegarde prête : choisis « Enregistrer dans Fichiers »', 'Backup ready: choose “Save to Files”')
                : context.tr('Sauvegarde prête : choisis où l\'enregistrer (Drive, Fichiers…)', 'Backup ready: choose where to save it (Drive, Files…)'));
      }
    } else {
      // Windows : un vrai chemin de dossier pour y copier le fichier.
      // ignore: deprecated_member_use
      final folder = await FilePicker.getDirectoryPath(dialogTitle: context.tr('Où enregistrer la sauvegarde ?', 'Where to save the backup?'));
      if (folder == null) return;
      final dest = p.join(folder, p.basename(file.path));
      await file.copy(dest);
      if (context.mounted) showSnack(context, context.tr('Sauvegarde enregistrée : $dest', 'Backup saved: $dest'));
    }
  } catch (e) {
    if (context.mounted) showSnack(context, '$e');
  }
}

/// Restaure une sauvegarde : complète (.flo, appliquée au redémarrage) ou
/// légère (.json : favoris, playlists, compteurs).
Future<void> restoreBackupFlow(BuildContext context) async {
  final files = await FilePicker.pickFiles(type: FileType.any);
  final path = files.firstOrNull?.path;
  if (path == null || !context.mounted) return;
  await restoreBackupFile(context, path);
}

/// Restaure la sauvegarde [path] (choisie, ou reçue par « Ouvrir avec FLŌ »).
Future<void> restoreBackupFile(BuildContext context, String path) async {
  final library = context.read<Library>();
  if (p.extension(path).toLowerCase() == '.json') {
    try {
      final n = await library.importJson(await File(path).readAsString());
      if (context.mounted) showSnack(context, context.tr('$n titre(s) restauré(s)', '$n track(s) restored'));
    } catch (e) {
      if (context.mounted) showSnack(context, context.tr('Sauvegarde invalide : $e', 'Invalid backup: $e'));
    }
    return;
  }
  final info = Backup.inspect(path);
  if (info == null) {
    showSnack(context, context.tr('Ce fichier n\'est pas une sauvegarde FLŌ', 'This file is not a FLŌ backup'));
    return;
  }
  final date = info.created == null ? '' : ' ${context.tr('du', 'from')} ${MaterialLocalizations.of(context).formatShortDate(info.created!)}';
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Restaurer la sauvegarde$date ?', 'Restore the backup$date?')),
      content: Text(context.tr(
          'FLŌ ${info.version ?? ''} · ${formatBytes(info.bytes)}. La bibliothèque et les réglages actuels sont remplacés par ceux de la sauvegarde. '
              'FLŌ va se fermer : rouvre-le pour retrouver toutes tes données.',
          'FLŌ ${info.version ?? ''} · ${formatBytes(info.bytes)}. The current library and settings are replaced by the backup. '
              'FLŌ will close: reopen it to find all your data.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Restaurer', 'Restore'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await Backup(library.paths).stage(path);
  } catch (e) {
    if (context.mounted) showSnack(context, context.tr('Restauration impossible : $e', 'Restore failed: $e'));
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Presque fini', 'Almost done')),
      content: Text(isPhone
          ? context.tr('FLŌ va se fermer. Rouvre-le depuis l\'écran d\'accueil : tes données seront là.',
              'FLŌ will close. Reopen it from the Home Screen: your data will be there.')
          : context.tr('FLŌ va redémarrer avec tes données.', 'FLŌ will restart with your data.')),
      actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
    ),
  );
  // Restauration au démarrage, avant l'ouverture de la bibliothèque.
  if (!isPhone) {
    await Process.start(Platform.resolvedExecutable, const [], mode: ProcessStartMode.detached);
  }
  exit(0);
}
