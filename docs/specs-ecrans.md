# Spécifications d'écrans — FLŌ V1 (locale)

Portée : phase 1 (MVP local) du cahier de conception. Plateformes : iOS et Windows. Les écrans marqués *(V2+)* sont prévus dans la navigation, mais masqués en V1.

Maquettes interactives : [`design/maquettes/index.html`](../design/maquettes/index.html).

## Navigation

| Plateforme | Structure |
|------------|-----------|
| iOS | Barre d'onglets en bas : **Accueil · Bibliothèque · Recherche · Réglages**. Mini-lecteur flottant au-dessus de la barre. |
| Windows | Barre latérale à gauche (mêmes entrées) + barre de lecture en bas. Mini-lecteur détachable, toujours au premier plan. |
| ≥ 840 px de large | Mise en page « bureau » (barre latérale), y compris sur iPad. |

*Smart Import* et *Comptes* sont des entrées *(V2+)*, masquées en V1.

## E0 — Premier lancement

1. Écran de bienvenue : logo FLŌ, slogan, bouton **Commencer**.
2. Choix du thème : Adaptatif (par défaut), Sombre, OLED, Clair, Verre. Aperçu en direct.
3. Ajout de musique : **Importer des fichiers** / **Choisir un dossier** (Windows) / **Plus tard**. Texte : « Tes fichiers restent sur cet appareil. Aucun compte n'est nécessaire. »
4. Fin : ouverture de l'Accueil.

Critères d'acceptation : on peut tout passer ; aucune permission n'est demandée avant l'étape 3 ; l'onboarding ne s'affiche qu'une fois (réaffichable depuis les Réglages).

## E1 — Accueil

- **Reprendre** : dernière piste écoutée et position (depuis `PlaybackState`).
- **Ajouts récents** : 10 derniers titres importés (carrousel).
- **Tes playlists** : grille.
- **Favoris** : raccourci.
- État vide : illustration + bouton « Importer ta musique ».

## E2 — Bibliothèque

Onglets segmentés : **Titres · Albums · Artistes · Playlists · Favoris**.

- Titres : liste virtualisée (≥ 10 000 éléments à 60 i/s). Tri par titre, artiste, date d'ajout ou durée. Badge de disponibilité : `local` (V1), et `téléchargé`, `streaming`, `lien`, `expiré`, `indisponible` en V2+.
- Albums : grille de pochettes, puis détail de l'album (liste des pistes, lecture, aléatoire).
- Artistes : liste, puis albums et titres de l'artiste.
- Playlists : créer, renommer, supprimer (corbeille de 30 jours) et réordonner par glisser-déposer.
- Appui long ou clic droit sur un titre : Lire ensuite · Ajouter à la file · Ajouter à une playlist · Favori · Informations · Retirer de la bibliothèque (le fichier n'est pas supprimé).

## E3 — Recherche

- Champ unique, résultats pendant la frappe (debounce de 150 ms), via un index FTS5 de SQLite.
- Groupes : Titres, Albums, Artistes, Playlists.
- Filtres : *Hors ligne uniquement* (toujours vrai en V1), genre, année.
- Historique des recherches (désactivable dans *Private Mode*).

## E4 — Lecteur plein écran

- Pochette grande taille, titre, artiste, barre de progression déplaçable, temps écoulé et restant.
- Commandes : précédent · lecture/pause · suivant ; aléatoire ; répétition (aucune, liste, titre) ; favori ; volume (sur ordinateur).
- Fond adaptatif : palette extraite de la pochette, avec un fondu de 600 ms au changement de piste (désactivé si *réduire les animations* est actif).
- Boutons secondaires : **File d'attente** · **Paroles** (fichier `.lrc` local s'il existe) · **AutoRemix** (Smooth / Original en V1).
- Gestes iOS : glisser vers le bas pour réduire.

## E5 — File d'attente

- « En cours », puis « À suivre » (ajouts manuels), puis « Ensuite » (suite du contexte : album ou playlist).
- Réordonner, retirer, vider.

## E6 — Mini-lecteur

- iOS : barre au-dessus des onglets (pochette, titre, lecture/pause, suivant). Un appui ouvre E4.
- Windows : fenêtre de 320 × 96 sans bordure, toujours au premier plan, transparence réglable. Raccourci `Ctrl+Shift+M`.

## E7 — Réglages

| Section | Réglages V1 |
|---------|-------------|
| Apparence | Thème, intensité des animations, du flou et des couleurs, taille du texte. |
| Audio | AutoRemix (Original / Smooth), durée du fondu de 0 à 20 s (6 s par défaut), normalisation du volume, égaliseur (préréglages). |
| Bibliothèque et stockage | Dossiers surveillés (Windows), copier ou référencer les fichiers, espace utilisé, vider le cache des pochettes, réanalyser. |
| Confidentialité | Private Mode : historique d'écoute, historique de recherche. Aucune télémétrie en V1. |
| Sauvegarde | Exporter et restaurer la bibliothèque (JSON + base de données). |
| À propos | Version, licences open source, lien vers le dépôt. |

Chaque réglage a une valeur par défaut, une description et un bouton **Réinitialiser**.

## Comportements transverses

- Lecture en arrière-plan, écran verrouillé, commandes système (iOS : `MPNowPlayingInfoCenter` ; Windows : SMTC) et casque ou Bluetooth.
- Reprise après interruption (appel, changement de sortie) sans perte de position.
- Erreurs explicites, par exemple : « Fichier introuvable : il a peut-être été déplacé. Relocaliser ? »
- Accessibilité : contraste AA, Dynamic Type, navigation au clavier sur Windows, libellés pour lecteurs d'écran sur toutes les icônes.
- Langues : français (par défaut) et anglais.
