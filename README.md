# FLŌ

**FLŌ** est une application musicale universelle qui réunit toute ta musique au même endroit : écoute hors ligne, transitions intelligentes (AutoRemix), interface immersive et personnalisable. **Toute ta musique. Sans frontières. Sans interruption.**

## Contenu du dépôt

| Dossier | Contenu |
|---------|---------|
| `app/` | L'application Flutter (iOS, Android, Windows) |
| `docs/` | Cahier de conception (v1.1), spécifications d'écrans, backlog, décisions |
| `brand/` | Icône et logo FLŌ |
| `store/` | Fiche Microsoft Store (FR/EN) et captures |
| `.github/workflows/` | CI (tests) et release (Windows, iOS, Android) |

## Lancer l'app

Prérequis : Flutter 3.50 ou plus récent.

**iPhone** (sur le Mac, avec Xcode) :

```bash
cd app && flutter pub get && flutter run
```

Pour signer l'app, ouvre `app/ios/Runner.xcworkspace` dans Xcode et choisis ton équipe (Signing & Capabilities). Le bundle ID est `app.flo.music`.

**Windows** (avec Visual Studio 2022 « Desktop C++ » et [Rust/rustup](https://rustup.rs), requis par le plugin des touches multimédias) :

```bash
cd app && flutter pub get && flutter run -d windows
```

**Android** (avec le SDK Android et Java 17) :

```bash
cd app && flutter pub get && flutter run -d android
```

Sans `app/android/key.properties`, l'APK est signé avec une clé de test (voir [docs/android.md](docs/android.md)).

Tests : `cd app && flutter test`.

## Télécharger et publier

Les versions prêtes à installer (installateur Windows, version portable, IPA iOS, APK Android) sont dans les **Releases** du dépôt. iPhone : [docs/iphone.md](docs/iphone.md) ; Android : [docs/android.md](docs/android.md). Pour publier une version, sur le Microsoft Store (gratuit) ou sur GitHub, suis [docs/publication.md](docs/publication.md).

## Architecture (`app/lib`)

- `core/` : modèles, base SQLite (FTS5), import et tags, bibliothèque, doublons, paroles, palette, réglages
- `player/` : file d'attente, contrôleur à deux platines (fondu AutoRemix), filtres audio, interface `Deck` (media_kit)
- `platform/` : commandes système iOS et Android (audio_service et audio_session) et Windows (SMTC), fenêtre et mini-lecteur Windows
- `ui/` : écrans (accueil, bibliothèque, recherche, lecteur, réglages, statistiques, doublons, onboarding) et composants

## Aperçu

Style sombre et minimaliste : lecteur avec la pochette en plein écran (glisser pour changer de titre) et titre en très grand, fond flou aux couleurs de la pochette, dock en verre avec la pochette en cours au centre. Captures prises avec la vraie app et des morceaux de test aux pochettes unies :

![iPhone](docs/captures/iphone.png)
![Windows](docs/captures/windows.png)
