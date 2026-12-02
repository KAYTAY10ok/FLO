import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/tiktok.dart';
import '../core/web_agent.dart';

/// Accès au site TikTok dans une vue web cachée (Windows : WebView2, iPhone : WebKit).
///
/// La page TikTok tourne normalement avec la session de l'utilisateur ; FLŌ
/// garde une copie des réponses que la page charge elle-même (profil, liste
/// de sons favoris) et fait défiler la liste comme le ferait l'utilisateur.
class TikTokWeb implements TikTokBridge {
  TikTokWeb._();
  static final instance = TikTokWeb._();

  static final _site = WebUri('https://www.tiktok.com');

  /// Windows : environnement WebView2 (données dans le dossier de l'app).
  static WebViewEnvironment? environment;

  /// Prépare les vues web ; faux si l'appareil n'en a pas (WebView2 absent).
  static Future<bool> init(String dataDir) async {
    if (Platform.isIOS || Platform.isMacOS) return true;
    if (!Platform.isWindows) return false;
    try {
      if (await WebViewEnvironment.getAvailableVersion() == null) return false;
      environment = await WebViewEnvironment.create(settings: WebViewEnvironmentSettings(userDataFolder: dataDir));
      return true;
    } catch (e) {
      debugPrint('WebView2 indisponible : $e');
      return false;
    }
  }

  static CookieManager get _cookies => CookieManager.instance(webViewEnvironment: environment);

  /// Un seul accès à la fois (les cookies sont partagés entre les vues web).
  Future<void> _lock = Future.value();

  Future<T> _exclusive<T>(Future<T> Function() work) {
    final run = _lock.then((_) => work());
    _lock = run.then((_) {}, onError: (_) {});
    return run;
  }

  // ------------------------------------------------------------ Session

  /// Session TikTok actuelle de la vue web (cookies), ou null si pas connecté.
  static Future<String?> currentSession() async {
    final cookies = await _cookies.getCookies(url: _site);
    final list = [
      for (final c in cookies)
        {
          'name': c.name,
          'value': '${c.value ?? ''}',
          'domain': c.domain,
          'path': c.path ?? '/',
          'expires': c.expiresDate,
          'secure': c.isSecure ?? true,
          'httpOnly': c.isHttpOnly ?? false,
        },
    ];
    return hasTikTokSession(list) ? jsonEncode(list) : null;
  }

  /// Efface la session TikTok de la vue web (avant d'ajouter un autre compte).
  static Future<void> clearSession() async {
    final m = _cookies;
    for (final c in await m.getCookies(url: _site)) {
      await m.deleteCookie(url: _site, name: c.name, domain: c.domain, path: c.path ?? '/');
    }
    await m.deleteCookies(url: _site);
  }

  static Future<void> _restore(String session) async {
    await clearSession();
    final m = _cookies;
    for (final c in (jsonDecode(session) as List).cast<Map>()) {
      final value = '${c['value'] ?? ''}';
      if (value.isEmpty) continue;
      await m.setCookie(
        url: _site,
        name: c['name'] as String,
        value: value,
        domain: (c['domain'] as String?) ?? '.tiktok.com',
        path: (c['path'] as String?) ?? '/',
        expiresDate: c['expires'] as int?,
        isSecure: c['secure'] as bool? ?? true,
        isHttpOnly: c['httpOnly'] as bool? ?? false,
      );
    }
  }

  // ------------------------------------------------------------ Pages

  /// Copie des réponses JSON de la page (fetch et XHR) contenant des sons ou un profil.
  static const _hook = r'''
(function () {
  if (window.__floHook) return; window.__floHook = true;
  window.__floBuf = [];
  function keep(url, text) {
    try {
      if (!text || text.length > 4000000) return;
      if (text.indexOf('playUrl') < 0 && text.indexOf('play_url') < 0 && text.indexOf('uniqueId') < 0) return;
      window.__floBuf.push({ u: String(url || ''), t: text });
    } catch (e) {}
  }
  var f = window.fetch;
  if (f) window.fetch = function () {
    var args = arguments;
    return f.apply(this, args).then(function (r) {
      try { var u = r.url || ''; if (u.indexOf('/api/') >= 0) r.clone().text().then(function (t) { keep(u, t); }).catch(function () {}); } catch (e) {}
      return r;
    });
  };
  var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (m, u) { this.__floUrl = u; return open.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function () {
    var x = this;
    x.addEventListener('load', function () {
      try { var u = String(x.__floUrl || ''); if (u.indexOf('/api/') >= 0 && (x.responseType === '' || x.responseType === 'text')) keep(u, x.responseText); } catch (e) {}
    });
    return send.apply(this, arguments);
  };
})();
''';

  /// Ouvre [url] dans une vue web cachée, avec la session, et exécute [work].
  Future<T> _page<T>(String session, String url, Future<T> Function(_Page page) work) => _exclusive(() async {
        await _restore(session);
        final loaded = Completer<void>();
        final view = HeadlessInAppWebView(
          webViewEnvironment: environment,
          initialUrlRequest: URLRequest(url: WebUri(url)),
          initialSettings: InAppWebViewSettings(
            userAgent: desktopUserAgent,
            mediaPlaybackRequiresUserGesture: true,
            javaScriptEnabled: true,
            isInspectable: kDebugMode,
          ),
          initialUserScripts: UnmodifiableListView([
            UserScript(source: _hook, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          ]),
          onLoadStop: (_, _) {
            if (!loaded.isCompleted) loaded.complete();
          },
          onReceivedError: (_, request, error) {
            if (request.isForMainFrame == true && !loaded.isCompleted) loaded.completeError(TikTokException('TikTok injoignable : ${error.description}'));
          },
        );
        try {
          await view.run();
          await loaded.future.timeout(const Duration(seconds: 40), onTimeout: () {});
          final c = view.webViewController;
          if (c == null) throw TikTokException('Vue web TikTok indisponible');
          return await work(_Page(c));
        } finally {
          await view.dispose();
        }
      });

  // ------------------------------------------------------------ TikTokBridge

  @override
  Future<TikTokProfile> profile(String session) => _page(session, 'https://www.tiktok.com/profile', (page) async {
        await page.wait(const Duration(seconds: 2));
        final data = await page.universalData();
        final found = parseProfile(data);
        if (found != null) return found;
        // Repli : /profile redirige vers /@pseudo.
        final url = (await page.c.getUrl())?.toString() ?? '';
        final id = RegExp(r'tiktok\.com/@([^/?#]+)').firstMatch(url)?.group(1);
        if (id == null) throw TikTokException('Session TikTok expirée : reconnecte le compte', sessionExpired: true);
        return TikTokProfile(uniqueId: Uri.decodeComponent(id));
      });

  @override
  Future<List<TikTokSound>> favoriteSounds(String session, TikTokProfile who, {int? max, void Function(int count)? progress}) =>
      _page(session, who.profileUrl, (page) async {
        await page.wait(const Duration(seconds: 3));
        if (!await page.clickTab(const ['favorites-tab', 'favorite-tab'], const ['Favoris', 'Favorites', 'Favoritos', 'Preferiti', 'Favoriten'])) {
          throw TikTokException('Onglet Favoris introuvable sur TikTok (session expirée ?)', sessionExpired: true);
        }
        await page.wait(const Duration(seconds: 2));
        await page.drain(); // réponses des vidéos favorites : ignorées
        if (!await page.clickTab(const ['favorites-sound', 'favorite-sound', 'sound-tab', 'music-tab'], const ['Sons', 'Sounds', 'Sonidos', 'Suoni', 'Musique', 'Music'])) {
          throw TikTokException('Favoris › Sons introuvable sur le site TikTok');
        }
        final sounds = <String, TikTokSound>{};
        var still = 0;
        final end = DateTime.now().add(const Duration(minutes: 3));
        while (still < 5 && DateTime.now().isBefore(end) && (max == null || sounds.length < max)) {
          await page.wait(const Duration(milliseconds: 1500));
          final before = sounds.length;
          for (final (_, text) in await page.drain()) {
            try {
              // Seuls les sons listés pour eux-mêmes (pas ceux des vidéos).
              for (final s in extractSounds(jsonDecode(text), skipVideos: true)) {
                sounds.putIfAbsent(s.id, () => s);
              }
            } catch (_) {}
          }
          progress?.call(sounds.length);
          still = sounds.length == before ? still + 1 : 0;
          await page.scrollDown();
        }
        final list = sounds.values.toList();
        return max == null ? list : list.take(max).toList();
      });

  @override
  Future<TikTokSound?> soundFromLink(String session, String url) => _page(session, url, (page) async {
        await page.wait(const Duration(seconds: 2));
        final id = soundIdFromUrl((await page.c.getUrl())?.toString() ?? url);
        final sounds = extractSounds(await page.universalData());
        for (final (_, text) in await page.drain()) {
          try {
            sounds.addAll(extractSounds(jsonDecode(text)));
          } catch (_) {}
        }
        if (sounds.isEmpty) return null;
        return sounds.where((s) => s.id == id).firstOrNull ?? sounds.first;
      });
}

/// Outils sur une page TikTok ouverte.
class _Page {
  _Page(this.c);
  final InAppWebViewController c;

  Future<void> wait(Duration d) => Future<void>.delayed(d);

  Future<Object?> universalData() async {
    final raw = await c.evaluateJavascript(source: '''
      (function () {
        var e = document.getElementById('__UNIVERSAL_DATA_FOR_REHYDRATION__') || document.getElementById('SIGI_STATE');
        return e ? e.textContent : null;
      })()''');
    if (raw is! String || raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// Réponses copiées depuis le dernier appel : (lien, texte).
  Future<List<(String, String)>> drain() async {
    final raw = await c.evaluateJavascript(source: 'JSON.stringify((window.__floBuf || []).splice(0))');
    if (raw is! String) return const [];
    try {
      return [for (final e in (jsonDecode(raw) as List).cast<Map>()) ('${e['u']}', '${e['t']}')];
    } catch (_) {
      return const [];
    }
  }

  /// Clique un onglet repéré par son attribut `data-e2e` ou, sinon, son texte.
  Future<bool> clickTab(List<String> e2e, List<String> labels) async {
    final result = await c.evaluateJavascript(source: '''
      (function () {
        var keys = ${jsonEncode(e2e)}, labels = ${jsonEncode(labels.map((l) => l.toLowerCase()).toList())};
        var all = Array.prototype.slice.call(document.querySelectorAll('[data-e2e]'));
        var el = all.find(function (e) { var k = (e.getAttribute('data-e2e') || '').toLowerCase(); return keys.some(function (x) { return k.indexOf(x) >= 0; }); });
        if (!el) {
          var nodes = Array.prototype.slice.call(document.querySelectorAll('[role="tab"], button, p, span, div'));
          el = nodes.find(function (e) { return e.children.length <= 2 && labels.indexOf((e.textContent || '').trim().toLowerCase()) >= 0; });
        }
        if (!el) return false;
        el.scrollIntoView({ block: 'center' });
        el.click();
        return true;
      })()''');
    return result == true;
  }

  /// Fait défiler la page et les listes (chargement des sons suivants).
  Future<void> scrollDown() => c.evaluateJavascript(source: '''
      (function () {
        window.scrollTo(0, document.body.scrollHeight);
        var els = document.querySelectorAll('div, main, section');
        for (var i = 0; i < els.length; i++) {
          var e = els[i];
          if (e.scrollHeight > e.clientHeight + 80) e.scrollTop = e.scrollHeight;
        }
      })()''');
}
