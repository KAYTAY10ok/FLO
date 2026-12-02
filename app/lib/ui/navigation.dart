import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Ouvre une page dans l'onglet courant (la barre de lecture reste visible).
Future<T?> pushPage<T>(BuildContext context, Widget page) {
  final route = defaultTargetPlatform == TargetPlatform.iOS
      ? CupertinoPageRoute<T>(builder: (_) => page)
      : MaterialPageRoute<T>(builder: (_) => page);
  return Navigator.of(context).push(route);
}

/// Ouvre une page plein écran par-dessus tout (lecteur, réglages modaux).
Future<T?> pushRoot<T>(BuildContext context, Widget page, {bool fullscreenDialog = false}) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<T>(builder: (_) => page, fullscreenDialog: fullscreenDialog));
