import 'package:material_ui/material_ui.dart';

/// Ouvre une page dans l'onglet courant (la barre de lecture reste visible).
/// MaterialPageRoute passe par le thème : sur iPhone, transition iOS (glisser
/// pour revenir) ET fond de page opaque (Backdrop) ; une CupertinoPageRoute
/// directe laissait la page transparente, la précédente apparaissant dessous.
Future<T?> pushPage<T>(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<T>(builder: (_) => page));

/// Ouvre une page plein écran par-dessus tout (lecteur, réglages modaux).
Future<T?> pushRoot<T>(BuildContext context, Widget page, {bool fullscreenDialog = false}) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<T>(builder: (_) => page, fullscreenDialog: fullscreenDialog));
