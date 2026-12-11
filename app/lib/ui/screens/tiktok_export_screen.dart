import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/accounts_service.dart';
import '../../core/http_util.dart' as http;
import '../../core/library.dart';
import '../../core/models.dart';
import '../../core/settings.dart';
import '../../core/web_agent.dart';
import '../../platform/tiktok_web.dart';
import '../i18n.dart';
import '../widgets/common.dart';
import 'add_screen.dart' show importTikTokExportFile;
import '../../core/device.dart';

/// Récupération des sons favoris par l'export officiel de TikTok, sans
/// manipuler de fichier : la page « Télécharger tes données » s'ouvre dans
/// FLŌ (session déjà connectée) ; le fichier téléchargé est importé tout seul.
/// Sur ordinateur, un export téléchargé ailleurs (navigateur) est aussi
/// repéré dans le dossier Téléchargements.
class TikTokExportScreen extends StatefulWidget {
  const TikTokExportScreen({super.key, this.account});
  final Account? account;

  static Future<void> open(BuildContext context, {Account? account}) {
    final settings = context.read<Settings>();
    final requested = DateTime.fromMillisecondsSinceEpoch(settings.tiktokExportRequestedAt);
    if (DateTime.now().difference(requested) > const Duration(days: 30)) {
      settings.tiktokExportRequestedAt = DateTime.now().millisecondsSinceEpoch;
    }
    return Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => TikTokExportScreen(account: account)));
  }

  @override
  State<TikTokExportScreen> createState() => _TikTokExportScreenState();
}

class _TikTokExportScreenState extends State<TikTokExportScreen> {
  Timer? _watch;
  bool _loading = true;
  String? _busy;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // Ordinateur : export téléchargé (ici ou dans le navigateur) repéré dans Téléchargements.
    if (!isPhone) _watch = Timer.periodic(const Duration(seconds: 4), (_) => _scan());
  }

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_done || _busy != null) return;
    final n = await context.read<AccountsService>().scanForTikTokExport();
    if (n > 0 && mounted) _finish(context.tr('$n son(s) favori(s) importé(s) depuis ton export TikTok', '$n favorite sound(s) imported from your TikTok export'));
  }

  void _finish(String message) {
    if (_done) return;
    _done = true;
    _watch?.cancel();
    showSnack(context, message);
    Navigator.of(context).maybePop();
  }

  /// Fichier téléchargé depuis la page : récupéré avec la session TikTok, puis importé.
  Future<void> _download(DownloadStartRequest req) async {
    if (_busy != null || _done) return;
    final service = context.read<AccountsService>();
    final library = context.read<Library>();
    setState(() => _busy = context.tr('Téléchargement de ton export…', 'Downloading your export…'));
    try {
      final url = req.url.toString();
      final name = (req.suggestedFilename?.isNotEmpty ?? false) ? req.suggestedFilename! : 'tiktok_export_${DateTime.now().millisecondsSinceEpoch}.zip';
      final dir = Directory(p.join(library.paths.support.path, 'exports'))..createSync(recursive: true);
      final dest = p.join(dir.path, name);
      final headers = service.tiktok == null ? const <String, String>{} : await service.tiktok!.requestHeaders(url);
      await http.downloadAny(url, dest, headers: headers);
      if (!mounted) return;
      setState(() => _busy = context.tr('Import de tes sons favoris…', 'Importing your favorite sounds…'));
      _done = true;
      _watch?.cancel();
      final nav = Navigator.of(context);
      await importTikTokExportFile(context, dest, into: widget.account);
      if (mounted) nav.maybePop();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = null);
        showSnack(context, context.tr('Téléchargement impossible : $e', 'Download failed: $e'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final desktop = !isPhone;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Mes sons favoris TikTok', 'My TikTok favorite sounds')),
        bottom: _loading || _busy != null ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Text(
            _busy ??
                context.tr(
                    'TikTok ne donne tes sons favoris que dans l\'export de tes données :\n'
                        '1. Ci-dessous, choisis le format JSON, puis « Demander les données ».\n'
                        '2. TikTok le prépare (de quelques minutes à quelques jours).\n'
                        '3. C\'est tout : FLŌ vérifie tout seul (à chaque ouverture et toutes les 30 minutes) et importe tes sons dès qu\'ils sont prêts.'
                        '${desktop ? '\nTéléchargé dans ton navigateur ? FLŌ le repère aussi dans Téléchargements.' : ''}',
                    'TikTok only gives your favorite sounds in your data export:\n'
                        '1. Below, pick JSON, then “Request data”.\n'
                        '2. TikTok prepares it (minutes to days).\n'
                        '3. That\'s it: FLŌ checks on its own (at every launch and every 30 minutes) and imports your sounds once ready.'
                        '${desktop ? '\nDownloaded in your browser? FLŌ also spots it in Downloads.' : ''}'),
            style: t.textTheme.bodySmall,
          ),
        ),
        Expanded(
          child: InAppWebView(
            webViewEnvironment: TikTokWeb.environment,
            initialUrlRequest: URLRequest(url: WebUri('https://www.tiktok.com/setting/download-your-data')),
            initialSettings: InAppWebViewSettings(
              userAgent: desktopUserAgent,
              mediaPlaybackRequiresUserGesture: true,
              useOnDownloadStart: true,
              transparentBackground: true,
            ),
            initialUserScripts: UnmodifiableListView([UserScript(source: TikTokWeb.silence, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START)]),
            onLoadStart: (_, _) {
              if (mounted) setState(() => _loading = true);
            },
            onLoadStop: (_, _) {
              if (mounted) setState(() => _loading = false);
            },
            onDownloadStartRequest: (_, req) => _download(req),
          ),
        ),
      ]),
    );
  }
}
