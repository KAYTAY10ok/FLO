# Publier FLŌ

| Canal | Coût | État |
|-------|------|------|
| **Release GitHub** | Gratuit | Automatique : une étiquette `vX.Y.Z` compile et publie (voir plus bas) |
| **Microsoft Store** | Gratuit pour les particuliers depuis 2025 | Prêt : paquet MSIX, fiche FR/EN et captures. À toi de créer le compte et de soumettre. |
| App Store (iPhone) | 99 $ par an (Apple Developer Program) | Exclu pour l'instant : payant |
| Google Play | 25 $ une fois | Exclu : payant, et l'app n'a pas encore de version Android |

> Le dépôt est **privé** : les fichiers de la release ne se téléchargent qu'en étant connecté au compte GitHub. Pour les partager publiquement (et pour l'URL de la politique de confidentialité demandée par le Store), rends le dépôt public, ou publie `docs/confidentialite.md` dans un *gist* public.

---

## 1. Release GitHub (automatique)

Une nouvelle version est publiée **toute seule** dès qu'elle arrive sur `main` :

1. Change `version:` dans `app/pubspec.yaml` et ajoute `docs/release-notes/vX.Y.Z.md`.
2. Fusionne sur `main`. Le workflow `.github/workflows/auto-release.yml` crée l'étiquette `vX.Y.Z` et la release (avec les notes), puis appelle `release.yml`.

`release.yml` construit et attache, environ 15 à 20 minutes plus tard :
1. **Windows** (machine `windows-latest`) :
   - `FLO-Setup-X.Y.Z-windows-x64.exe` : installateur Inno Setup (sans droits administrateur) ;
   - `FLO-X.Y.Z-windows-x64-portable.zip` : version portable ;
   - `FLO-X.Y.Z-store.msix` : paquet Store, **seulement** si les variables Store ci-dessous existent.
2. **iOS** (Mac Intel `macos-15-intel`, car les Mac ARM de GitHub sont souvent saturés) : `FLO-X.Y.Z-ios-unsigned.ipa`.

Une release publiée à la main sur GitHub (Releases › Draft a new release) déclenche aussi la construction. Si un fichier manque, Actions › Release › **Run workflow** reconstruit une release existante (étiquette, plateforme, machine Mac).

Les compilations tournent aussi à chaque push sur une branche `claude/**`, pour vérifier qu'elles passent, sans publier.

Les minutes GitHub Actions d'un dépôt privé sont gratuites dans la limite du forfait (2 000 minutes par mois ; une minute macOS en compte 10, une minute Windows 2). Une release consomme environ 300 minutes de ce forfait.

## 2. Microsoft Store (gratuit)

### Créer le compte (une seule fois)
1. Va sur la page développeur du Microsoft Store et clique sur **« Get started for free »**. C'est ce parcours qui est gratuit ; d'autres pages d'inscription affichent encore l'ancien tarif.
2. Choisis un compte **Individual**, puis vérifie ton identité (pièce d'identité et selfie, selon le pays).

### Réserver le nom et récupérer l'identité
1. Dans Partner Center : **Apps and games › New product › MSIX or PWA app**, puis réserve le nom **FLŌ** (ou « FLO Music » si « FLŌ » est déjà pris).
2. Ouvre **Product management › Product identity** et note ces trois valeurs :
   - `Package/Identity/Name`, par exemple `12345FLO.FLOMusic` ;
   - `Package/Identity/Publisher`, par exemple `CN=ABCD1234-…` ;
   - `Package/Properties/PublisherDisplayName`.

### Générer le paquet MSIX
**Option A, par GitHub (recommandé).**
1. Dans le dépôt, va dans **Settings › Secrets and variables › Actions › Variables** et crée :
   - `MS_STORE_IDENTITY_NAME` = Package/Identity/Name
   - `MS_STORE_PUBLISHER` = Package/Identity/Publisher
   - `MS_STORE_PUBLISHER_DISPLAY_NAME` = PublisherDisplayName
2. Pousse une nouvelle étiquette : la release contiendra `FLO-X.Y.Z-store.msix`.

**Option B, sur un PC Windows.**

```bash
cd app && flutter build windows --release
```

```bash
dart run msix:create --store --identity-name "<Name>" --publisher "<Publisher>" --publisher-display-name "<DisplayName>"
```

### Soumettre
1. **Pricing and availability** : Gratuit, tous les marchés (ou la Suisse et la France pour commencer).
2. **Properties** : catégorie *Music* ; confidentialité : « Oui, l'app peut accéder à des informations personnelles » → **non** ; URL de la politique de confidentialité (voir l'encadré en haut).
3. **Age ratings** : remplis le questionnaire IARC (aucun contenu généré ni chat) ; résultat attendu : 3+.
4. **Packages** : téléverse le fichier `.msix`.
5. **Store listings** : copie les textes de `store/microsoft-store/fiche.md` et ajoute les captures de `store/microsoft-store/captures/` (1920 × 1080).
6. **Submit to the Store**. La certification prend en général de quelques heures à 3 jours.

## 3. iPhone sans payer

Le plus simple : la source SideStore (installer une fois, mises à jour en un geste, renouvellement automatique), voir [`docs/iphone.md`](iphone.md).

Android : chaque release contient `FLO-android.apk`, à installer directement sur le téléphone, voir [`docs/android.md`](android.md).


L'App Store demande l'abonnement payant. Deux façons gratuites d'installer FLŌ sur **ton** iPhone :

- **Depuis le Mac** (le plus simple) : `cd app && flutter run`, avec ton identifiant Apple gratuit (voir le README).
- **Avec l'IPA de la release** : installe [Sideloadly](https://sideloadly.io) ou [AltStore](https://altstore.io) sur ton Mac ou PC, branche l'iPhone, choisis `FLO-…-ios-unsigned.ipa` et connecte-toi avec ton identifiant Apple. L'outil signe l'app pour ton iPhone.

Dans les deux cas, une app signée avec un compte gratuit **expire au bout de 7 jours** : il suffit de la réinstaller (AltStore peut le faire automatiquement). On ne peut pas la distribuer à d'autres personnes de cette façon.

Le jour où tu prends l'abonnement Apple, TestFlight et l'App Store deviennent possibles : la fiche Store et les captures pourront servir de base.
