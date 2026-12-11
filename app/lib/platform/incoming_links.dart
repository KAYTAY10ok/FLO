import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Liens envoyés à FLŌ depuis une autre app : TikTok (ou YouTube, Safari…)
/// › Partager › FLŌ. Le lien est gardé ici jusqu'à ce que la boîte d'envoi
/// ([ShareInbox]) l'ajoute en arrière-plan.
///
/// Chemins de réception (iPhone), pour ne rien perdre :
/// - boîte partagée avec l'extension (on reste sur TikTok) : lue par le
///   canal `flo/links` (`flo://add?text=…&via=inbox`) dès que FLŌ tourne ;
/// - FLŌ ouvert par l'extension (`flo://add?text=…`), en secours : lien
///   gardé côté natif dès l'ouverture, puis lu ici ;
/// - le lien profond de Flutter (`pushRouteInformation`), en dernier recours.
class IncomingLinks extends ChangeNotifier with WidgetsBindingObserver {
  IncomingLinks({MethodChannel? channel, bool? native})
      : _channel = channel ?? const MethodChannel('flo/links'),
        _native = native ?? (Platform.isIOS || Platform.isAndroid);

  static final instance = IncomingLinks();

  final MethodChannel _channel;

  /// Canal natif présent (iPhone : extension de partage ; Android : écran de partage).
  final bool _native;
  final _pending = <String>[];
  final _seen = <String, DateTime>{};
  bool _started = false;

  /// Liens reçus, pas encore ajoutés.
  List<String> get pending => List.unmodifiable(_pending);

  /// FLŌ a été ouvert par l'extension (secours quand elle ne peut pas lui
  /// passer le lien en restant sur TikTok) : écran « Envoyé » à montrer.
  bool openedByShare = false;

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
    final uri = Uri.tryParse(raw.trim());
    // Fichier reçu (« Ouvrir avec FLŌ ») : export TikTok, sauvegarde, musique.
    if (uri != null && uri.scheme == 'file') {
      _files.add(uri.toFilePath());
      notifyListeners();
      return true;
    }
    final text = textOf(raw);
    if (text == null) return false;
    final now = DateTime.now();
    // Même partage reçu par deux chemins : comparé sans « via ».
    final key = text;
    final last = _seen[key];
    _seen[key] = now;
    if (last == null || now.difference(last) > const Duration(seconds: 20)) {
      _pending.add(text);
      // « via=inbox » : passé sans ouvrir FLŌ (on est resté sur TikTok).
      if (Uri.tryParse(raw.trim())?.queryParameters['via'] != 'inbox') openedByShare = true;
      notifyListeners();
    }
    return true;
  }

  /// Notification système (iPhone), pour un envoi ajouté pendant que FLŌ
  /// est en arrière-plan.
  Future<void> notify(String title, String body) async {
    if (!_native) return;
    try {
      await _channel.invokeMethod<void>('notify', {'title': title, 'body': body});
    } on MissingPluginException {
      // Pas de notifications natives ici.
    } on PlatformException catch (e) {
      debugPrint('Notification : $e');
    }
  }

  /// Demande l'autorisation d'afficher des notifications (une fois).
  Future<void> requestNotifications() async {
    if (!_native) return;
    try {
      await _channel.invokeMethod<void>('requestNotifications');
    } on MissingPluginException {
      // Pas de notifications natives ici.
    } on PlatformException catch (e) {
      debugPrint('Notifications : $e');
    }
  }

  /// Confie chaque lien reçu (maintenant et plus tard) à [add].
  void forward(void Function(String text) add) {
    void drain() {
      for (final text in take()) {
        add(text);
      }
    }

    addListener(drain);
    drain();
  }

  final _files = <String>[];

  /// Prend les fichiers reçus pour les importer.
  List<String> takeFiles() {
    final out = List<String>.of(_files);
    _files.clear();
    return out;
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
