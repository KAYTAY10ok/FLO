import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../core/library.dart';
import 'i18n.dart';
import 'widgets/common.dart';

/// Exporte une playlist en M3U (lisible par VLC, foobar2000, Winamp…).
Future<void> exportPlaylistM3u(BuildContext context, int playlistId) async {
  final library = context.read<Library>();
  final pl = library.playlist(playlistId);
  if (pl == null) return;
  final safe = pl.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  try {
    final uri = await FilePicker.saveFile(
      fileName: '$safe.m3u8',
      bytes: Uint8List.fromList(utf8.encode(library.exportM3u(playlistId))),
      mimeType: 'audio/x-mpegurl',
      dialogTitle: context.tr('Exporter la playlist', 'Export playlist'),
    );
    if (uri != null && context.mounted) showSnack(context, context.tr('Playlist exportée', 'Playlist exported'));
  } catch (e) {
    if (context.mounted) showSnack(context, '$e');
  }
}

/// Importe une playlist M3U/M3U8 ; les fichiers manquants sont signalés.
Future<void> importPlaylistM3u(BuildContext context) async {
  final library = context.read<Library>();
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['m3u', 'm3u8']);
  final path = files.firstOrNull?.path;
  if (path == null || !context.mounted) return;
  try {
    final bytes = await File(path).readAsBytes();
    // M3U8 = UTF-8 ; les vieux M3U sont souvent en Latin-1.
    final content = path.toLowerCase().endsWith('.m3u8') ? utf8.decode(bytes, allowMalformed: true) : _decodeLoose(bytes);
    final (_, found, missing) = await library.importM3u(content, baseDir: p.dirname(path), name: p.basenameWithoutExtension(path));
    if (!context.mounted) return;
    showSnack(
      context,
      missing == 0
          ? context.tr('Playlist importée : $found titre(s)', 'Playlist imported: $found track(s)')
          : context.tr('Playlist importée : $found titre(s), $missing introuvable(s)', 'Playlist imported: $found track(s), $missing missing'),
    );
  } catch (e) {
    if (context.mounted) showSnack(context, context.tr('Playlist illisible : $e', 'Unreadable playlist: $e'));
  }
}

String _decodeLoose(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}
