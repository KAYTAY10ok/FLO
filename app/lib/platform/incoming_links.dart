import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Liens envoyés à FLŌ depuis une autre app : TikTok (ou YouTube, Safari…)
/// › Partager › FLŌ. L'extension de partage ouvre `flo://add?text=…` ; le
/// lien est gardé ici jusqu'à ce que l'écran principal l'ajoute, comme un
/// lien collé (son TikTok jouable, nom, image).
///
/// Deux chemins de réception, pour ne rien perdre au démarrage :
/// - le canal `flo/links` (iPhone) : le lien est gardé côté natif dès
///   l'ouverture de l'app, puis lu ici ;
/// - le lien profond de Flutter (`pushRouteInformation`), en secours.
class IncomingLinks extends ChangeNotifier with WidgetsBindingObserver {
  IncomingLinks({MethodChannel? channel, bool? native})
      : _channel = channel ?? const MethodChannel('flo/links'),
        _native = native ?? Platform.isIOS;

  static final instance = IncomingLinks();

  final MethodChannel _channel;

  /// Canal natif présent (iPhone : extension de partage).
  final bool _native;
  final _pending = <String>[];
  final _seen = <String, DateTime>{};
  bool _started = false;

  /// Liens reçus, pas encore ajoutés.
  List<String> get pending => List.unmodifiable(_pending);

  /// Lien reçu (`flo://add?text=…`) → texte à ajouter, sinon null.
  static String? textOf(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'flo') return null;
    final text = uri.queryParameters['text'] ?? uri.queryParameters['url'];
    return text == null || text.trim().isEmpty ? null : text.trim();
  }

  /// Écoute les liens (à appeler une fois, avant `runApp`).
  void start() {
    if (_started) return;
    _started = true;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    // Démarrage par un lien, livré comme route initiale.
    receive(binding.platformDispatcher.defaultRouteName);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') await fetch();
    });
    fetch();
  }

  /// Liens gardés côté natif (iPhone).
  Future<void> fetch() async {
    if (!_native) return;
    try {
      final links = await _channel.invokeListMethod<String>('take') ?? const [];
      for (final l in links) {
        receive(l);
      }
    } on MissingPluginException {
      // Pas de partage natif sur cette plateforme.
    } on PlatformException catch (e) {
      debugPrint('Liens reçus : $e');
    }
  }

  /// Lien reçu : gardé s'il vient de « Partager › FLŌ ». Le même partage
  /// reçu deux fois de suite (canal natif et lien profond) n'est ajouté
  /// qu'une fois.
  bool receive(String raw) {
    final text = textOf(raw);
    if (text == null) return false;
    final now = DateTime.now();
    final last = _seen[raw];
    _seen[raw] = now;
    if (last == null || now.difference(last) > const Duration(seconds: 20)) {
      _pending.add(text);
      notifyListeners();
    }
    return true;
  }

  /// Prend les liens reçus pour les ajouter.
  List<String> take() {
    final out = List<String>.of(_pending);
    _pending.clear();
    return out;
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async => receive(routeInformation.uri.toString());

  @override
  void dispose() {
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) fetch();
  }
}
