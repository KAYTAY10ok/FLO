# flutter_inappwebview_android 1.1.3 (adapté)

Copie de [flutter_inappwebview_android](https://pub.dev/packages/flutter_inappwebview_android)
1.1.3 (licence Apache 2.0, voir `LICENSE`), utilisée par FLŌ via
`dependency_overrides` dans `app/pubspec.yaml`.

Seul `android/build.gradle` change, repris de la version 1.2.0-beta.3 pour
fonctionner avec les outils Android récents exigés par Flutter (AGP 9) :

- `proguard-android-optimize.txt` au lieu de `proguard-android.txt` ;
- `compileSdk = flutter.compileSdkVersion` et Java 17.

À retirer dès qu'une version stable du paquet le corrige.
