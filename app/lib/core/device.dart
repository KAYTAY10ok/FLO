import 'dart:io';

/// Téléphone (iPhone ou Android) : pas de dossiers suivis ni de
/// glisser-déposer, fichiers copiés dans l'app, « Partager › FLŌ ».
bool get isPhone => Platform.isIOS || Platform.isAndroid;
