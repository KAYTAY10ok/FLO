# FLŌ sur Android

FLŌ pour Android est un fichier **APK** publié avec chaque version, sur la page Releases du dépôt.

## Installer (une seule fois)
1. Sur le téléphone, ouvre ce lien dans Chrome :
   ```
   https://github.com/KAYTAY10ok/FLO/releases/latest/download/FLO-android.apk
   ```
   Il donne toujours la dernière version.
2. Ouvre le fichier téléchargé. Android demande d'autoriser Chrome (ou « Fichiers ») à **installer des applications inconnues** : active-le pour cette app, puis reviens et touche **Installer**.
3. Si Play Protect affiche un avertissement : **Plus de détails › Installer quand même**. FLŌ n'est pas sur le Play Store, c'est normal.
4. Au premier lancement, autorise les **notifications** : elles confirment les sons ajoutés et pilotent la lecture.

`FLO-android-ancien-telephone.apk` est seulement pour les téléphones de plus de 8 ans environ (processeur 32 bits). Si `FLO-android.apk` affiche « Application non installée » ou « incompatible », prends celui-là.

## Mettre à jour sans rien perdre
Télécharge et ouvre la nouvelle version de la même façon : Android l'installe **par-dessus** l'ancienne (même signature). Musique, sons TikTok, playlists, comptes et réglages sont gardés. Ne désinstalle pas FLŌ avant.

## Partager › FLŌ depuis TikTok (sans quitter TikTok)
Dans TikTok, sur un son ou une vidéo : **Partager › Plus (…) › FLŌ** (ou « Copier le lien » puis colle-le dans FLŌ).
- Tu restes sur TikTok : un message « Envoyé à FLŌ ✓ » s'affiche.
- FLŌ ajoute le son en arrière-plan dans **« Envoyés à FLŌ »**, avec son nom et son image, le télécharge pour l'écoute hors ligne, puis affiche une notification.
- Un son déjà partagé n'est jamais ajouté deux fois.

Astuce : dans la feuille de partage d'Android, un appui long sur FLŌ permet de l'**épingler** en premier.

## Importer tes données TikTok (zip)
Dans FLŌ : **Ajouter › Liens et vidéos › Export TikTok / Instagram** (ou « J'ai le fichier » dans la carte TikTok), puis choisis le `.zip` (ou `user_data_tiktok.json`) reçu de TikTok. Ou, depuis l'app Fichiers : ouvre le zip avec FLŌ, ou **Partager › FLŌ**.
Réimporter un export plus récent n'ajoute que les nouveaux sons.

## Télécharger pour écouter hors ligne
**Bibliothèque › Téléchargements** : tout, les plus récents ou une sélection. L'espace libre est affiché et FLŌ prévient au-delà de 10 Go. L'écran reste allumé pendant le téléchargement ; il reprend tout seul si FLŌ a été fermé.

## Reconnaître un son
Onglet **Reconnaître** : FLŌ joue le son et tu lances **Shazam** (le bouton « Ouvrir l'app Shazam » l'ouvre, ou propose de l'installer) ou l'Assistant Google (« c'est quoi cette chanson ? ») pour avoir le vrai titre. Gratuit, sans compte.

## Pour la personne qui publie les versions
Les APK sont signés avec une clé gardée dans le dépôt **chiffrée** (`app/android/flo-release.jks.enc`, AES-256). Seul son mot de passe est secret : il doit être enregistré une fois dans **Settings › Secrets and variables › Actions** du dépôt, sous le nom `ANDROID_KEYSTORE_PASSWORD`.
- Sans ce secret, la release est publiée sans APK (avertissement dans GitHub Actions).
- Pour ajouter l'APK à une release déjà publiée : **Actions › Release › Run workflow**, étiquette `vX.Y.Z`, plateforme `android`.
- Ne change jamais de clé : les téléphones refuseraient la mise à jour, et il faudrait désinstaller FLŌ (données perdues sans sauvegarde).
- Chaque version doit augmenter le nombre après le `+` dans `app/pubspec.yaml` (par exemple `1.9.0+12` puis `1.10.0+13`) : Android refuse une mise à jour qui ne l'augmente pas.
