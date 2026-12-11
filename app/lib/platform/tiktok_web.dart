import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/http_util.dart' as http;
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
    if (Platform.isIOS || Platform.isMacOS || Platform.isAndroid) return true;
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
  /// Les demandes urgentes (son partagé ou collé) passent devant les tâches
  /// de fond (détails de milliers de sons, export…).
  final _urgent = <Future<void> Function()>[];
  final _normal = <Future<void> Function()>[];
  bool _running = false;

  Future<T> _exclusive<T>(Future<T> Function() work, {bool urgent = false}) {
    final done = Completer<T>();
    (urgent ? _urgent : _normal).add(() async {
      try {
        done.complete(await work());
      } catch (e, s) {
        done.completeError(e, s);
      }
    });
    _pump();
    return done.future;
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (_urgent.isNotEmpty || _normal.isNotEmpty) {
        await (_urgent.isNotEmpty ? _urgent.removeAt(0) : _normal.removeAt(0))();
      }
    } finally {
      _running = false;
    }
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
          // Toujours en millisecondes (WebView2 donne des secondes).
          'expires': cookieExpiryMs(c.expiresDate),
          'secure': c.isSecure ?? true,
          'httpOnly': c.isHttpOnly ?? false,
          'sameSite': c.sameSite?.toNativeValue(),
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

  static String? _sessionId(List<Map> cookies) =>
      cookies.where((c) => c['name'] == 'sessionid' && '${c['value'] ?? ''}'.isNotEmpty).map((c) => '${c['value']}').firstOrNull;

  /// Remet la session du compte dans les vues web, sauf si elle y est déjà.
  static Future<void> _restore(String session) async {
    // Sans compte (lien public) : on garde les cookies tels quels.
    if (session.isEmpty) return;
    final wanted = (jsonDecode(session) as List).cast<Map>();
    final m = _cookies;
    final current = [for (final c in await m.getCookies(url: _site)) {'name': c.name, 'value': '${c.value ?? ''}'}];
    final id = _sessionId(wanted);
    if (id != null && _sessionId(current) == id) return; // déjà connecté avec ce compte
    await clearSession();
    for (final c in wanted) {
      final value = '${c['value'] ?? ''}';
      if (value.isEmpty) continue;
      final sameSite = HTTPCookieSameSitePolicy.fromNativeValue(c['sameSite'] as String?);
      await m.setCookie(
        url: _site,
        name: c['name'] as String,
        value: value,
        domain: (c['domain'] as String?) ?? '.tiktok.com',
        path: (c['path'] as String?) ?? '/',
        // Anciennes sessions : expirations parfois enregistrées en secondes.
        expiresDate: cookieExpiryMs(c['expires']),
        isSecure: c['secure'] as bool? ?? true,
        isHttpOnly: c['httpOnly'] as bool? ?? false,
        sameSite: sameSite,
      );
    }
  }

  // ------------------------------------------------------------ Pages

  /// Copie des réponses JSON de la page (fetch et XHR) contenant des sons ou un profil.
  /// Aucun son ni vidéo dans les vues TikTok de FLŌ (la page lancerait
  /// sinon la vidéo en arrière-plan pendant la lecture des données).
  static const silence = r'''
(function () {
  if (window.__floSilent) return; window.__floSilent = true;
  try {
    var mute = function (m) { try { m.muted = true; m.volume = 0; m.pause(); } catch (e) {} };
    HTMLMediaElement.prototype.play = function () { mute(this); return Promise.resolve(); };
    document.addEventListener('play', function (e) { if (e.target && e.target.pause) mute(e.target); }, true);
    document.addEventListener('playing', function (e) { if (e.target && e.target.pause) mute(e.target); }, true);
    setInterval(function () { document.querySelectorAll('video, audio').forEach(mute); }, 500);
  } catch (e) {}
})();
''';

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
  Future<T> _page<T>(String session, String url, Future<T> Function(_Page page) work, {bool mobile = false, bool urgent = false, void Function(DownloadStartRequest request)? onDownload}) => _exclusive(urgent: urgent, () async {
        await _restore(session);
        final loaded = Completer<void>();
        final view = HeadlessInAppWebView(
          webViewEnvironment: environment,
          // Taille d'un écran d'ordinateur : sans elle, la page ne charge pas
          // la suite des listes (défilement infini) et masque des onglets.
          initialSize: mobile ? const Size(430, 932) : const Size(1366, 900),
          initialUrlRequest: URLRequest(url: WebUri(url)),
          initialSettings: InAppWebViewSettings(
            userAgent: mobile ? mobileUserAgent : desktopUserAgent,
            mediaPlaybackRequiresUserGesture: true,
            javaScriptEnabled: true,
            useOnDownloadStart: onDownload != null,
            isInspectable: kDebugMode,
          ),
          initialUserScripts: UnmodifiableListView([
            UserScript(source: silence, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
            UserScript(source: _hook, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          ]),
          onLoadStop: (_, _) {
            if (!loaded.isCompleted) loaded.complete();
          },
          onDownloadStartRequest: onDownload == null ? null : (_, request) => onDownload(request),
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
          // Page vidée avant fermeture : plus aucun son ne peut continuer.
          try {
            await view.webViewController?.evaluateJavascript(source: "document.querySelectorAll('video, audio').forEach(function (m) { m.pause(); m.removeAttribute('src'); m.load(); });");
            await view.webViewController?.loadUrl(urlRequest: URLRequest(url: WebUri('about:blank')));
          } catch (_) {}
          await view.dispose();
        }
      });

  // ------------------------------------------------------------ TikTokBridge

  @override
  Future<TikTokProfile> profile(String session) => _page(session, 'https://www.tiktok.com/', (page) async {
        await page.wait(const Duration(seconds: 2));
        final found = await page.findProfile();
        if (found != null) return found;
        final url = (await page.c.getUrl())?.toString() ?? '';
        if (url.contains('/login')) throw TikTokException('Session TikTok expirée : reconnecte le compte', sessionExpired: true);
        throw TikTokException('Profil TikTok introuvable (page : $url)');
      });

  /// Profil du compte connecté dans une vue web visible (juste après la connexion).
  static Future<TikTokProfile?> profileIn(InAppWebViewController c) => _Page(c).findProfile();

  @override
  Future<List<TikTokSound>> favoriteSounds(String session, TikTokProfile who, {int? max, void Function(int count)? progress}) async {
    // Version ordinateur d'abord ; sans Favoris › Sons (ou sans aucun son
    // lisible), la version mobile du site.
    try {
      final desktop = await _favoriteSounds(session, who, max: max, progress: progress, mobile: false);
      if (desktop.isNotEmpty) return desktop;
    } on TikTokException catch (e) {
      if (!e.noSoundsTab) rethrow;
    }
    final phone = await _favoriteSounds(session, who, max: max, progress: progress, mobile: true);
    if (phone.isEmpty) throw TikTokException('TikTok n\'affiche pas tes sons favoris sur son site', noSoundsTab: true);
    return phone;
  }

  Future<List<TikTokSound>> _favoriteSounds(String session, TikTokProfile who, {int? max, void Function(int count)? progress, required bool mobile}) =>
      _page(session, who.profileUrl, mobile: mobile, (page) async {
        // Onglets cherchés pendant quelques secondes (la page se construit en JavaScript).
        if (!await page.clickTab(const ['favorites-tab', 'favorite-tab'], const ['Favoris', 'Favorites', 'Favoritos', 'Preferiti', 'Favoriten'],
            within: const Duration(seconds: 20))) {
          final url = (await page.c.getUrl())?.toString() ?? '';
          if (url.contains('/login')) throw TikTokException('Session TikTok expirée : reconnecte le compte', sessionExpired: true);
          throw TikTokException('Onglet Favoris introuvable sur ton profil TikTok (page : $url)', noSoundsTab: true);
        }
        await page.wait(const Duration(seconds: 2));
        await page.drain(); // réponses des vidéos favorites : ignorées
        if (!await page.clickTab(const ['favorites-sound', 'favorite-sound', 'sound-tab', 'music-tab', 'favorites-music'],
            const ['Sons', 'Sounds', 'Sonidos', 'Suoni', 'Musique', 'Music', 'Sound'],
            within: const Duration(seconds: 10))) {
          throw TikTokException('TikTok n\'affiche pas tes sons favoris sur son site', noSoundsTab: true);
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
          // Secours : sons affichés dans la page (liens /music/…), si la liste
          // n'est pas passée par une réponse lisible.
          for (final s in await page.soundsInPage()) {
            sounds.putIfAbsent(s.id, () => s);
          }
          progress?.call(sounds.length);
          still = sounds.length == before ? still + 1 : 0;
          await page.scrollDown();
        }
        final list = sounds.values.toList();
        return max == null ? list : list.take(max).toList();
      });

  @override
  Future<TikTokProfile?> publicProfile(String session, String uniqueId) => _page(session, 'https://www.tiktok.com/@$uniqueId', (page) async {
        for (var i = 0; i < 10; i++) {
          await page.wait(const Duration(milliseconds: 700));
          final p = parsePublicProfile(await page.universalData());
          if (p != null) return p;
        }
        return null;
      });

  static const _exportPage = 'https://www.tiktok.com/setting/download-your-data';

  /// État de la page « Télécharger tes données » (et clics utiles, une fois chacun).
  static const _exportScript = r'''
(function (mode) {
  var body = document.body ? (document.body.innerText || '') : '';
  if (document.querySelector('input[type=password]')) return 'needsUser';
  var els = Array.prototype.slice.call(document.querySelectorAll('button, [role=button], [role=tab], [role=radio], label, a, div, span, p'));
  function find(re, clickable) {
    return els.find(function (e) {
      var t = (e.textContent || '').trim();
      if (!re.test(t) || e.children.length > 3) return false;
      if (!clickable) return true;
      return !e.disabled && e.getAttribute('aria-disabled') !== 'true';
    });
  }
  if (mode === 'request') {
    var json = find(/^json$/i, true);
    if (json && !window.__floJson) { json.click(); window.__floJson = 1; return 'clicked'; }
    var req = find(/^(demander les données|request data|solicitar datos|daten anfordern|richiedi i dati|richiedi dati)$/i, true);
    if (req && !window.__floReq) { req.click(); window.__floReq = 1; return 'clicked'; }
    if (window.__floReq) return 'requested';
    if (/en attente|pending|in attesa|ausstehend|pendiente/i.test(body)) return 'pending';
    return 'waiting';
  }
  var tab = find(/^(télécharger les données|download data|descargar datos|daten herunterladen|scarica i dati)$/i, true);
  if (tab && !window.__floTab) { tab.click(); window.__floTab = 1; return 'clicked'; }
  var dl = find(/^(télécharger|download|descargar|herunterladen|scarica)$/i, true);
  if (dl && !window.__floDl) { dl.click(); window.__floDl = 1; return 'clicked'; }
  if (window.__floDl) return 'downloading';
  if (/en attente|pending|in attesa|ausstehend|pendiente/i.test(body)) return 'pending';
  return 'waiting';
})''';

  @override
  Future<DataExportState> requestDataExport(String session) => _page(session, _exportPage, (page) async {
        for (var i = 0; i < 30; i++) {
          await page.wait(const Duration(milliseconds: 900));
          final state = await page.c.evaluateJavascript(source: "$_exportScript('request')");
          switch (state) {
            case 'requested':
              await page.wait(const Duration(seconds: 2));
              return DataExportState.requested;
            case 'pending':
              return DataExportState.pending;
            case 'needsUser':
              return DataExportState.needsUser;
          }
        }
        return DataExportState.failed;
      });

  @override
  Future<(String?, DataExportState?)> downloadDataExport(String session, String destDir) async {
    final got = Completer<DownloadStartRequest>();
    return _page(session, _exportPage, onDownload: (r) {
      if (!got.isCompleted) got.complete(r);
    }, (page) async {
      for (var i = 0; i < 30 && !got.isCompleted; i++) {
        await page.wait(const Duration(milliseconds: 900));
        final state = await page.c.evaluateJavascript(source: "$_exportScript('download')");
        if (state == 'needsUser') return (null, DataExportState.needsUser);
        if (state == 'pending' && i > 8) return (null, DataExportState.pending);
      }
      if (!got.isCompleted) return (null, DataExportState.pending);
      final req = await got.future;
      final url = req.url.toString();
      // Fichier fabriqué par la page (blob:) : à télécharger dans la page visible.
      if (!url.startsWith('http')) return (null, DataExportState.needsUser);
      final name = (req.suggestedFilename?.isNotEmpty ?? false) ? req.suggestedFilename! : 'tiktok_export_${DateTime.now().millisecondsSinceEpoch}.zip';
      Directory(destDir).createSync(recursive: true);
      final dest = '$destDir${Platform.pathSeparator}$name';
      await http.downloadAny(url, dest, headers: await requestHeaders(url));
      return (dest, null);
    });
  }

  @override
  Future<Map<String, String>> requestHeaders(String url) async {
    try {
      final cookies = await _cookies.getCookies(url: WebUri(url));
      final site = await _cookies.getCookies(url: _site);
      final all = <String, String>{for (final c in [...site, ...cookies]) c.name: '${c.value ?? ''}'};
      if (all.isEmpty) return const {};
      return {'Cookie': all.entries.map((e) => '${e.key}=${e.value}').join('; ')};
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<List<int>?> fetchInPage(String session, String url) => _page(session, 'https://www.tiktok.com/robots.txt', (page) async {
        // Même origine que le site : les cookies de la session accompagnent la requête.
        await page.c.evaluateJavascript(source: '''
          window.__floBytes = null;
          fetch(${jsonEncode(url)}, { credentials: 'include', referrer: 'https://www.tiktok.com/' })
            .then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.arrayBuffer(); })
            .then(function (b) {
              var u = new Uint8Array(b), s = '', i;
              for (i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
              window.__floBytes = btoa(s);
            })
            .catch(function (e) { window.__floBytes = 'ERR:' + e; });''');
        for (var i = 0; i < 120; i++) {
          await page.wait(const Duration(milliseconds: 250));
          final raw = await page.c.evaluateJavascript(source: 'window.__floBytes');
          if (raw is! String) continue;
          if (raw.startsWith('ERR:')) return null;
          return base64Decode(raw);
        }
        return null;
      });

  @override
  Future<void> soundsByIds(String session, List<String> ids, void Function(TikTokSound sound) found) async {
    if (ids.isEmpty) return;
    await _page(session, 'https://www.tiktok.com/music/son-${ids.first}', (page) async {
      final left = ids.toSet();
      void take(TikTokSound s) {
        if (left.remove(s.id)) found(s);
      }

      // 1. Le premier son : données de sa page.
      for (var i = 0; i < 8 && left.contains(ids.first); i++) {
        await page.wait(const Duration(milliseconds: 700));
        final s = soundOfPage(await page.universalData(), url: 'https://www.tiktok.com/music/son-${ids.first}');
        if (s != null && s.id == ids.first) take(s);
      }
      // 2. Les suivants : demandés par la page elle-même (comme quand on ouvre
      //    un son sur le site), quatre à la fois, sans recharger la page.
      final rest = ids.where(left.contains).toList();
      for (var i = 0; i < rest.length; i += 4) {
        final batch = rest.skip(i).take(4).toList();
        await page.c.evaluateJavascript(source: '''
          window.__floBatch = null;
          Promise.all(${jsonEncode(batch)}.map(function (id) {
            return fetch('/api/music/detail/?musicId=' + id + '&language=fr', { credentials: 'include' })
              .then(function (r) { return r.text(); }).catch(function () { return ''; });
          })).then(function (all) { window.__floBatch = JSON.stringify(all); });''');
        for (var k = 0; k < 40; k++) {
          await page.wait(const Duration(milliseconds: 250));
          final raw = await page.c.evaluateJavascript(source: 'window.__floBatch');
          if (raw is! String) continue;
          for (final text in (jsonDecode(raw) as List).cast<String>()) {
            try {
              for (final s in extractSounds(jsonDecode(text))) {
                take(s);
              }
            } catch (_) {}
          }
          break;
        }
        await page.wait(const Duration(milliseconds: 300));
      }
      // 3. Ceux que la page n'a pas pu donner : leur propre page (plus lent).
      for (final id in ids.where(left.contains).take(6).toList()) {
        final url = 'https://www.tiktok.com/music/son-$id';
        await page.c.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
        for (var i = 0; i < 8 && left.contains(id); i++) {
          await page.wait(const Duration(milliseconds: 700));
          final s = soundOfPage(await page.universalData(), url: url);
          if (s != null && s.id == id) take(s);
        }
      }
    });
  }

  @override
  Future<TikTokSound?> soundFromLink(String session, String url, {bool urgent = false}) => _page(session, url, urgent: urgent, (page) async {
        // Lien court (vm.tiktok.com) : la page suit la redirection ; on attend
        // les données de la vidéo ou du son, quelques secondes au plus.
        for (var i = 0; i < 12; i++) {
          await page.wait(const Duration(milliseconds: 800));
          final here = (await page.c.getUrl())?.toString() ?? url;
          final found = soundOfPage(await page.universalData(), url: here);
          if (found != null && found.playUrl != null) return found;
          for (final (_, text) in await page.drain()) {
            try {
              final s = soundOfPage(jsonDecode(text), url: here);
              if (s != null && s.playUrl != null) return s;
            } catch (_) {}
          }
          if (i == 11 && found != null) return found;
        }
        return null;
      });
}

/// Outils sur une page TikTok ouverte.
class _Page {
  _Page(this.c);
  final InAppWebViewController c;

  Future<void> wait(Duration d) => Future<void>.delayed(d);

  /// Compte connecté : données de la page, lien du profil, ou infos du compte.
  Future<TikTokProfile?> findProfile() async {
    final fromData = parseProfile(await universalData());
    if (fromData != null) return fromData;
    final fromUrl = profileIdFromUrl((await c.getUrl())?.toString() ?? '');
    if (fromUrl != null) return TikTokProfile(uniqueId: fromUrl);
    final link = await c.evaluateJavascript(source: '''
      (function () {
        var a = document.querySelector('a[data-e2e="nav-profile"]') || document.querySelector('[data-e2e="profile-icon"]')?.closest('a');
        return a ? a.getAttribute('href') : null;
      })()''');
    final fromLink = link is String ? profileIdFromUrl(link) : null;
    // Infos du compte (même requête que le site pour l'utilisateur connecté).
    await c.evaluateJavascript(source: '''
      window.__floAcct = null;
      fetch('/passport/web/account/info/?aid=1988', { credentials: 'include' })
        .then(function (r) { return r.text(); })
        .then(function (t) { window.__floAcct = t; })
        .catch(function () { window.__floAcct = ''; });''');
    for (var i = 0; i < 20; i++) {
      await wait(const Duration(milliseconds: 250));
      final raw = await c.evaluateJavascript(source: 'window.__floAcct');
      if (raw is! String) continue;
      try {
        final acct = parsePassportAccount(jsonDecode(raw));
        if (acct != null) return acct;
      } catch (_) {}
      break;
    }
    return fromLink == null ? null : TikTokProfile(uniqueId: fromLink);
  }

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

  /// Sons affichés dans la page : liens `/music/…` avec leur titre et image.
  Future<List<TikTokSound>> soundsInPage() async {
    final raw = await c.evaluateJavascript(source: r"""
      (function () {
        var out = [], seen = {};
        document.querySelectorAll('a[href*="/music/"]').forEach(function (a) {
          var m = (a.getAttribute('href') || '').match(/music\/[^?#]*?-?(\d{6,})/);
          if (!m || seen[m[1]]) return;
          var card = a.closest('[data-e2e], li, div') || a;
          var img = a.querySelector('img') || card.querySelector('img');
          var title = (a.getAttribute('title') || a.textContent || (img && img.getAttribute('alt')) || '').trim();
          var author = '';
          var sub = card.querySelector('[data-e2e*="author"], [class*="Author"], [class*="author"]');
          if (sub) author = (sub.textContent || '').trim();
          seen[m[1]] = 1;
          out.push({ id: m[1], title: title, authorName: author, coverLarge: img ? img.src : null });
        });
        return JSON.stringify(out);
      })()""");
    if (raw is! String) return const [];
    try {
      return [
        for (final e in (jsonDecode(raw) as List).cast<Map>())
          TikTokSound(
            id: '${e['id']}',
            title: '${e['title'] ?? ''}'.trim().isEmpty ? 'Son TikTok' : '${e['title']}'.split('\n').first.trim(),
            author: '${e['authorName'] ?? ''}'.trim(),
            cover: e['coverLarge'] is String && (e['coverLarge'] as String).startsWith('http') ? e['coverLarge'] as String : null,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Clique un onglet repéré par son attribut `data-e2e` ou, sinon, son texte ;
  /// réessaie pendant [within] (la page se construit progressivement).
  Future<bool> clickTab(List<String> e2e, List<String> labels, {Duration within = Duration.zero}) async {
    final end = DateTime.now().add(within);
    while (true) {
      if (await _clickOnce(e2e, labels)) return true;
      if (DateTime.now().isAfter(end)) return false;
      await wait(const Duration(milliseconds: 800));
    }
  }

  Future<bool> _clickOnce(List<String> e2e, List<String> labels) async {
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
