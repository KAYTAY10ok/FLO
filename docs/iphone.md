# FLŌ sur iPhone : installer une fois, mettre à jour comme une app normale

Avec un identifiant Apple gratuit, Apple limite toute app installée hors App Store à **7 jours**. Aucune app ne peut lever cette limite.
- **Sans payer** : **SideStore** renouvelle FLŌ automatiquement en arrière-plan, et affiche chaque nouvelle version avec un bouton « Mettre à jour ».
- **En payant** (compte développeur Apple, 99 €/an) : l'app dure un an.

## Mettre à jour sans rien perdre

Pour iOS, une nouvelle version est une **mise à jour** (et non une nouvelle app) si elle a le même identifiant et la même signature que celle installée. Tes données restent alors dans l'app : musique, sons TikTok, playlists, comptes connectés et réglages.

### Tu as installé FLŌ avec Sideloadly : continue avec Sideloadly
1. Télécharge la nouvelle `FLO-…-ios-unsigned.ipa` (page Releases).
2. Dans Sideloadly, installe-la **avec le même identifiant Apple et les mêmes réglages que la première fois**, sans supprimer FLŌ de l'iPhone.
   - Ne change pas le « bundle ID ».
   - Garde les extensions (sinon « Partager › FLŌ » n'apparaît pas).
3. iOS remplace l'app : tout est gardé.

Rappel : avec Sideloadly, il faut réinstaller FLŌ tous les 7 jours (même méthode, données gardées).

### Passer à SideStore (renouvellement automatique) : une seule fois, avec une sauvegarde
SideStore donne à FLŌ un identifiant à lui. Pour iOS, c'est donc une autre app, avec un dossier de données vide. La sauvegarde complète fait le lien :

1. Dans FLŌ (installé avec Sideloadly) : **Réglages › Sauvegarde › Sauvegarde complète** › « Tout ».
2. Choisis **Enregistrer dans Fichiers** (iCloud Drive ou « Sur mon iPhone »). Le fichier `FLO-sauvegarde-….flo` reste là même si FLŌ est supprimé.
3. Supprime l'ancien FLŌ (seulement maintenant), puis installe FLŌ depuis SideStore (étape suivante).
4. Au premier lancement, touche **« Tu avais déjà FLŌ ? Restaurer tes données »** et choisis le fichier `.flo`. FLŌ se ferme : rouvre-le, tout est revenu (sons hors ligne et connexion TikTok compris).

Ensuite, toutes les mises à jour passent par SideStore et gardent tes données.

## 1. Installer FLŌ depuis SideStore (une seule fois)

1. Ouvre **SideStore** › onglet **Sources** › **+**.
2. Colle cette adresse :
   ```
   https://github.com/KAYTAY10ok/FLO/releases/latest/download/source.json
   ```
3. La source **FLŌ** apparaît. Touche **FLŌ** › **Obtenir** (ou « Installer »).

## 2. Mises à jour : comme une app normale

À chaque nouvelle version publiée, SideStore › **Mes apps** affiche **Mettre à jour** sur FLŌ. Tes musiques et réglages sont gardés.

## 3. Ne plus jamais penser aux 7 jours

1. Dans SideStore › **Réglages**, active **Actualisation en arrière-plan** (Background Refresh).
2. App **Raccourcis** › **Automatisation** › **+** › **Heure de la journée**, par exemple tous les jours à 3 h :
   - action **SideStore › Actualiser toutes les apps** (Refresh All Apps) ;
   - choisis **Exécuter immédiatement**.
3. Garde l'app VPN de SideStore (LocalDevVPN ou StosVPN) prête comme d'habitude : SideStore en a besoin pour renouveler.

FLŌ est alors renouvelé tout seul chaque jour, bien avant les 7 jours.

## Si l'installation échoue
- **« maximum number of installed apps »** : un compte gratuit a droit à 3 apps installées à la fois (SideStore compte pour une). Supprime une app dont tu n'as plus besoin.
- **« App ID » / limite de 10 par semaine** : attends quelques jours. FLŌ en utilise deux depuis la 1.8.0 (l'app et son extension « Partager › FLŌ »).

## Partager › FLŌ depuis TikTok
Dans TikTok, sur un son ou une vidéo : **Partager › Autres (…) › FLŌ**.
- Tu restes sur TikTok : une petite fenêtre « Envoyé à FLŌ ✓ » s'affiche puis se ferme.
- FLŌ ajoute le son en arrière-plan, avec son nom et son image, dans la playlist **« Envoyés à FLŌ »**, et le télécharge pour l'écoute hors ligne. Une notification confirme l'ajout.
- Si FLŌ n'a pas tourné depuis longtemps, iOS peut le mettre en pause : le son est alors ajouté à la prochaine ouverture de FLŌ, rien n'est perdu.
- Un son déjà partagé n'est jamais ajouté deux fois.

Pour avoir FLŌ en premier dans la rangée des apps : fais-la défiler jusqu'à **Plus**, touche **Modifier** et ajoute FLŌ aux **Favoris**.

## Importer tes données TikTok (zip) depuis Fichiers
1. Enregistre le fichier reçu de TikTok (`TikTok_Data_….zip` ou `user_data_tiktok.json`) dans **Fichiers**.
2. Dans FLŌ : **Ajouter › Liens et vidéos › Export TikTok / Instagram** (ou « J'ai le fichier » dans la carte TikTok), puis choisis le fichier. Ou, dans Fichiers : appui long sur le fichier › **Partager › FLŌ**.
3. FLŌ importe tous les sons favoris. Si tu réimportes un export plus récent (par exemple 20 000 sons après 18 000), seuls les nouveaux sont ajoutés.

## Télécharger pour écouter hors ligne
Avant la 1.9.0, c'était dans **Ajouter › TikTok › « Hors ligne »**. C'est maintenant dans **Bibliothèque › Téléchargements** :
- **Tout télécharger**, **Les plus récents…** ou **Choisir des sons…** (recherche, playlists, tout sélectionner) ;
- l'espace libre de l'iPhone est affiché, et FLŌ prévient au-delà de 10 Go ;
- **Pause**, **Reprendre** et **Tout arrêter** ; la file reprend toute seule si FLŌ a été fermé.

Garde FLŌ ouvert (écran allumé) pendant un gros téléchargement : iOS coupe les apps en arrière-plan au bout de quelques minutes.

## Reconnaître un son (onglet « Reconnaître »)
FLŌ joue le son ; tu lances **Shazam** depuis le Centre de contrôle (ou l'app Shazam) pour avoir le vrai titre. Gratuit, sans compte.
Tu peux aussi chercher sur YouTube, ouvrir le son sur TikTok, ou **Noter le vrai titre** une fois trouvé.
