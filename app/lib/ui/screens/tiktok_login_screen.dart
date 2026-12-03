import 'dart:async';
import 'dart:collection';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/tiktok.dart';
import '../../core/web_agent.dart';
import '../../platform/tiktok_web.dart';
import '../i18n.dart';

/// Connexion TikTok dans l'app : la vraie page de connexion TikTok.
/// Dès que la session est ouverte, la page se ferme toute seule et renvoie
/// la session (cookies) et le profil ; tout le reste se fait en arrière-plan.
class TikTokLoginScreen extends StatefulWidget {
  const TikTokLoginScreen({super.key});

  /// Ouvre la connexion ; renvoie la session et le profil, ou null si annulée.
  static Future<(String, TikTokProfile?)?> open(BuildContext context) async {
    // Nouvelle connexion : on repart d'une session vide (ajout d'un autre compte).
    await TikTokWeb.clearSession();
    if (!context.mounted) return null;
    return Navigator.of(context).push<(String, TikTokProfile?)>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const TikTokLoginScreen()));
  }

  @override
  State<TikTokLoginScreen> createState() => _TikTokLoginScreenState();
}

class _TikTokLoginScreenState extends State<TikTokLoginScreen> {
  Timer? _poll;
  bool _loading = true;
  bool _done = false;
  bool _finishing = false;
  InAppWebViewController? _web;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(milliseconds: 1200), (_) => _check());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_done) return;
    final session = await TikTokWeb.currentSession();
    if (session == null || _done || !mounted) return;
    _done = true;
    _poll?.cancel();
    setState(() => _finishing = true);
    // Le profil est lu ici, dans la page où l'on vient de se connecter.
    TikTokProfile? who;
    final web = _web;
    if (web != null) {
      for (var i = 0; i < 6 && who == null; i++) {
        try {
          who = await TikTokWeb.profileIn(web);
        } catch (_) {}
        if (who == null) await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop((session, who));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Connexion à TikTok', 'Sign in to TikTok')),
        bottom: _loading || _finishing ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Text(
            _finishing
                ? context.tr('Connecté ! Lecture de ton profil…', 'Signed in! Reading your profile…')
                : context.tr('Connecte-toi comme d\'habitude (QR code avec l\'app TikTok, e-mail ou téléphone). FLŌ récupère ensuite tes sons favoris tout seul.',
                    'Sign in as usual (QR code with the TikTok app, email or phone). FLŌ then fetches your favorite sounds on its own.'),
            style: t.textTheme.bodySmall,
          ),
        ),
        Expanded(
          child: InAppWebView(
            webViewEnvironment: TikTokWeb.environment,
            initialUrlRequest: URLRequest(url: WebUri('https://www.tiktok.com/login')),
            initialSettings: InAppWebViewSettings(userAgent: desktopUserAgent, mediaPlaybackRequiresUserGesture: true, transparentBackground: true),
            // Pas de vidéo qui se lance avec le son pendant la connexion.
            initialUserScripts: UnmodifiableListView([UserScript(source: TikTokWeb.silence, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START)]),
            onWebViewCreated: (c) => _web = c,
            onLoadStop: (_, _) {
              if (mounted) setState(() => _loading = false);
              _check();
            },
            onLoadStart: (_, _) {
              if (mounted) setState(() => _loading = true);
            },
          ),
        ),
      ]),
    );
  }
}
