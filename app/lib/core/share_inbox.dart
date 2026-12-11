import 'dart:async';

import 'package:flutter/foundation.dart';

import 'accounts_service.dart';
import 'models.dart';
import 'settings.dart';

/// Résultat d'un envoi à FLŌ.
class ShareResult {
  const ShareResult(this.text, {this.tracks = const [], this.finds = 0, this.error, this.later = false});
  final String text;

  /// Sons ajoutés (rangés dans « Envoyés à FLŌ », téléchargés).
  final List<Track> tracks;

  /// Liens gardés dans « À trouver » (pas un son TikTok, ou introuvable).
  final int finds;
  final String? error;

  /// Échec passager : FLŌ réessaiera tout seul.
  final bool later;

  bool get ok => tracks.isNotEmpty;

  /// Message court (notification, bandeau), en français ou en anglais.
  String message({bool english = false}) {
    if (tracks.length == 1) {
      final t = tracks.single;
      return english ? '“${t.title}” added to ${AccountsService.sentPlaylist}' : '« ${t.title} » ajouté à ${AccountsService.sentPlaylist}';
    }
    if (tracks.isNotEmpty) {
      return english ? '${tracks.length} sounds added to ${AccountsService.sentPlaylist}' : '${tracks.length} sons ajoutés à ${AccountsService.sentPlaylist}';
    }
    if (later) {
      return english ? 'No connection: FLŌ will add the sound later' : 'Pas de connexion : FLŌ ajoutera le son plus tard';
    }
    // Autre lien (YouTube, Instagram…) : gardé pour plus tard.
    if (error == null) return english ? 'Link added to “To find”' : 'Lien ajouté à « À trouver »';
    return english ? 'Sound not found: link kept in “To find”' : 'Son introuvable : lien gardé dans « À trouver »';
  }
}

/// Envois à FLŌ (TikTok › Partager › FLŌ, liens collés) : gardés tant qu'ils
/// ne sont pas ajoutés, même si FLŌ est fermé, puis ajoutés un par un en
/// arrière-plan. Le son devient jouable, est rangé en tête de « Envoyés à
/// FLŌ » et téléchargé. Rien à attendre à l'écran : un message (ou une
/// notification si FLŌ est en arrière-plan) dit quand c'est fait.
class ShareInbox extends ChangeNotifier {
  ShareInbox({required this.accounts, required this.settings, this.notify});

  final AccountsService accounts;
  final Settings settings;

  /// Appelé pour chaque envoi traité (notification quand FLŌ est en arrière-plan).
  final Future<void> Function(ShareResult result)? notify;

  /// Dernier envoi traité (message affiché par l'écran principal).
  ShareResult? last;

  bool _working = false;
  bool get working => _working;

  /// Envois en attente.
  int get waiting => settings.shareQueue.length;

  /// Essais passagers déjà faits pour un envoi (pendant cette session).
  final _attempts = <String, int>{};

  /// Nouvel envoi (lien ou texte partagé contenant des liens).
  void add(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    settings.shareQueue = [...settings.shareQueue, t];
    notifyListeners();
    unawaited(run());
  }

  /// Ajoute les envois en attente (au démarrage, au retour dans FLŌ, à chaque
  /// nouvel envoi). Un échec passager (pas de réseau) reste en attente.
  Future<void> run() => _current ??= _run().whenComplete(() => _current = null);
  Future<void>? _current;

  Future<void> _run() async {
    _working = true;
    notifyListeners();
    final skipped = <String>{};
    try {
      while (true) {
        final text = settings.shareQueue.where((q) => !skipped.contains(q)).firstOrNull;
        if (text == null) break;
        ShareResult result;
        var again = false;
        try {
          final added = await accounts.addLinks(text);
          final tracks = [for (final a in added) ?a.track];
          again = tracks.isEmpty && added.any((a) => a.retry);
          result = ShareResult(
            text,
            tracks: tracks,
            finds: added.where((a) => a.track == null).length,
            error: added.map((a) => a.error).whereType<String>().firstOrNull,
          );
        } catch (e) {
          again = true;
          result = ShareResult(text, error: '$e');
        }
        final tries = (_attempts[text] ?? 0) + 1;
        // Trois essais au plus par session : le lien reste dans « À trouver ».
        if (again && tries < 3) {
          _attempts[text] = tries;
          skipped.add(text);
          result = ShareResult(text, error: result.error, later: true);
        } else {
          _attempts.remove(text);
          final queue = [...settings.shareQueue];
          queue.remove(text);
          settings.shareQueue = queue;
        }
        last = result;
        notifyListeners();
        try {
          await notify?.call(result);
        } catch (e) {
          debugPrint('Notification d\'envoi : $e');
        }
      }
    } finally {
      _working = false;
      notifyListeners();
    }
  }
}
