VISION PRODUIT / SPÉCIFICATIONS FONCTIONNELLES

# FLŌ

**Application musicale universelle** — *Toute ta musique. Sans frontières. Sans interruption.*

Une bibliothèque unique, un lecteur intelligent et une expérience qui évolue au rythme de la musique.

<img src="images/image1.png" style="width:6.68in;height:3.19686in" alt="Figure 1 — Concept original : bibliothèque Windows et lecteur iPhone. Maquette non fonctionnelle ; titres et illustrations fictifs." />

Figure 1 — Concept original : bibliothèque Windows et lecteur iPhone. Maquette non fonctionnelle ; titres et illustrations fictifs.

## La promesse

Rassembler ses musiques, retrouver celles découvertes dans des vidéos, écouter ses fichiers autorisés sans connexion et passer d’un morceau à l’autre avec des transitions naturelles. Le tout dans une interface épurée, personnalisable et intégrée à chaque appareil.

| **Public**   | **Premières plateformes** | **Direction**                                   |
|--------------|---------------------------|-------------------------------------------------|
| Grand public | Windows + iOS             | Hybride, personnalisable, sans publicité propre |

Version 1.1 • 30 novembre 2026 • Nom commercial : **FLŌ** • Document évolutif

CAHIER DE CONCEPTION / 02

# Vision et périmètre

Le produit doit devenir le centre de la vie musicale de l’utilisateur, sans imposer une source unique.

## Sommaire

| **Page** | **Contenu**                                        |
|----------|----------------------------------------------------|
| 3        | Parcours et bibliothèque universelle               |
| 4        | Identité visuelle et interface adaptative          |
| 5        | Lecture, hors ligne et expérience audio            |
| 6        | AutoRemix et file d’attente intelligente           |
| 7        | Smart Import : vidéos et favoris                   |
| 8        | Reconnaissance, versions et doublons               |
| 9        | Intégrations natives et widgets                    |
| 10       | Stockage, synchronisation et confidentialité       |
| 11       | Connecteurs et limites des plateformes             |
| 12       | Architecture technique et développement avec IA    |
| 13       | Fonctions complémentaires et réglages              |
| 14       | Feuille de route, validation et décisions ouvertes |
| 15       | Références et conditions de réalisation            |

## Principes fondateurs

**Liberté —** Connecter plusieurs services ou utiliser seulement ses fichiers ; aucune obligation de compte pour les fonctions locales.

**Simplicité —** Les fonctions avancées restent accessibles sans encombrer le lecteur.

**Continuité —** Lecture, favoris et préférences suivent l’utilisateur sur les appareils compatibles.

**Respect des droits —** Pas de contournement des abonnements, publicités, DRM ou autorisations. L’expérience complète dépend des droits de chaque source.

CAHIER DE CONCEPTION / 03

# Bibliothèque et parcours

Un seul espace de recherche et d’organisation, même quand les morceaux proviennent de plusieurs sources.

## Navigation principale

| **Écran**    | **Fonction**                                                                                 |
|--------------|----------------------------------------------------------------------------------------------|
| Accueil      | Reprendre l’écoute, derniers ajouts, playlists et recommandations.                           |
| Bibliothèque | Titres, albums, artistes, playlists, favoris, fichiers locaux, téléchargements.              |
| Recherche    | Recherche unifiée par titre, artiste, album, source, humeur ou tags ; filtres hors ligne.    |
| Smart Import | Partager un lien ou un fichier, importer des favoris, consulter les tâches et les résultats. |
| Comptes      | Connecter, renommer, déconnecter et contrôler les permissions de chaque compte.              |
| Réglages     | Thèmes, audio, stockage, confidentialité, widgets et synchronisation.                        |

## Première utilisation

Choix du thème et du mode de stockage ; ouverture directe en mode local ou connexion facultative d’un compte. L’application explique ce qu’elle peut importer et lire avant de demander les permissions nécessaires. Un tutoriel court montre le partage d’une vidéo et la lecture hors ligne.

## Bibliothèque unifiée

**Un morceau, plusieurs sources —** Une fiche regroupe les liens disponibles, la pochette, les métadonnées, les variantes et les possibilités de lecture. L’utilisateur voit clairement quelle version est utilisée.

**Playlists —** Création, édition, réorganisation, favoris, import/export des listes autorisées et restauration après suppression accidentelle. Les listes restent utilisables même si une source devient indisponible.

**Disponibilité —** Indicateurs : local, téléchargé, streaming, lien uniquement, accès expiré, indisponible. Une recherche peut proposer une autre source autorisée, sans substitution silencieuse.

**Comptes multiples —** Plusieurs fournisseurs et, lorsque leur authentification le permet, plusieurs comptes d’un même fournisseur. Les favoris gardent leur provenance ; déconnecter un compte ne supprime pas automatiquement les fichiers personnels.

CAHIER DE CONCEPTION / 04

# Identité visuelle

Une interface qui laisse la musique au premier plan et s’adapte à son ambiance.

<img src="images/image2.png" style="width:6.68in;height:3.14914in" alt="Figure 2 — Trois thèmes adaptatifs illustratifs : bleu nocturne, corail dynamique et ambre chaleureux." />

Figure 2 — Trois thèmes adaptatifs illustratifs : bleu nocturne, corail dynamique et ambre chaleureux.

## Direction artistique

Combiner minimalisme OLED, surfaces translucides inspirées du verre, dégradés immersifs et animations sobres. Une pochette, un titre, les commandes essentielles et une progression lisible constituent le lecteur par défaut. Les panneaux avancés se déploient sur demande.

## Thèmes et personnalisation

**Adaptatif —** Extraire une palette de la pochette ; ajuster le contraste et, pour les fichiers analysables, moduler subtilement les effets avec l’énergie du morceau.

**Modes —** Clair, sombre, OLED, verre, immersif, couleurs fixes, thème système et thèmes personnalisés. Choisir l’intensité des animations, du flou et des couleurs.

**Transitions visuelles —** Fondu de palette et de pochette coordonné au passage de piste, sans flash ni effet brutal ; désactivation possible.

**Accessibilité —** Contraste suffisant, texte agrandissable, navigation clavier, lecteurs d’écran, réduction des animations et alternative textuelle aux visualisations.

CAHIER DE CONCEPTION / 05

# Lecteur et écoute hors ligne

La lecture doit rester stable et simple, même quand l’écran est verrouillé ou la connexion indisponible.

## Commandes essentielles

Lecture/pause, précédent/suivant, recherche dans la piste, répétition d’un titre ou d’une liste, lecture aléatoire, volume, favoris et file d’attente. Le lecteur compact se déplie en plein écran ; l’état de lecture reste cohérent dans l’application et les commandes système.

## Offline First

**Fichiers personnels —** Importer MP3, AAC, WAV, FLAC, Ogg/Opus et autres formats selon la compatibilité. L’utilisateur choisit de copier le fichier ou de le référencer lorsque le système le permet.

**Téléchargements —** Télécharger seulement les contenus dont la source autorise l’usage hors ligne. Choix de qualité, Wi-Fi uniquement, limite de stockage, priorité aux favoris, pause/reprise des tâches, vérification d’intégrité et suppression sélective.

**Mode avion —** Accéder aux titres déjà disponibles localement, aux métadonnées et aux pochettes mises en cache avec permission. Les éléments non disponibles sont signalés ; la file d’attente peut les ignorer sur demande.

**Arrière-plan —** Écran éteint ou verrouillé, application minimisée et commandes casque/Bluetooth. Un appareil entièrement éteint ne peut pas lire de musique ; les limitations de veille et de fermeture forcée sont respectées.

## Qualité et confort audio

**Égaliseur —** Préréglages et réglages personnalisés, normalisation de volume, limiteur anti-saturation et lecture sans coupure lorsque les pistes le permettent.

**Sorties audio —** Choix des périphériques disponibles, Bluetooth, AirPlay et périphériques système. Gestion des appels, changements de sortie et déconnexion du casque.

**Paroles —** Affichage synchronisé lorsque des paroles horodatées sont disponibles et autorisées ; possibilité de paroles non synchronisées ou absence d’affichage.

**Sans publicité propre —** Aucune insertion de publicité par l’application prévue. Les restrictions et annonces éventuellement imposées par un service tiers ne sont pas supprimées.

## Critères de réussite

Un album local est lisible en mode avion, écran verrouillé, avec commandes système. Reprise après interruption sans perte de position ; erreur explicite si un titre n’est pas accessible. Tester autonomie, latence, formats et changements de sortie.

CAHIER DE CONCEPTION / 06

# AutoRemix et écoute intelligente

Des transitions musicales douces et personnalisables, plutôt qu’un fondu identique sur tous les morceaux.

<img src="images/image3.png" style="width:6.68in;height:2.19486in" alt="Figure 3 — Deux pistes superposées dans une zone de transition. Courbes conceptuelles de gain, non issues d’un enregistrement." />

Figure 3 — Deux pistes superposées dans une zone de transition. Courbes conceptuelles de gain, non issues d’un enregistrement.

| **Mode**  | **Comportement**                                                                  |
|-----------|-----------------------------------------------------------------------------------|
| Smooth    | Fondu progressif à puissance équilibrée, priorité à la douceur.                   |
| DJ        | Alignement des temps, tempo et tonalité compatibles ; égalisation contrôlée.      |
| Cinematic | Transitions lentes, recherche d’intros/outros et changements d’ambiance.          |
| Smart     | Choisit automatiquement la technique en fonction des caractéristiques des pistes. |
| Original  | Aucun traitement ni chevauchement ; lecture classique.                            |

## Moteur de transition

Analyser BPM, grille rythmique, tonalité, énergie, structure et zones vocales. Précharger les deux pistes autorisées, choisir une zone de transition, limiter l’ajustement du tempo et éviter la superposition de voix lorsque possible. Prévoir un fondu simple si la confiance est faible ; ne jamais imposer un traitement à un contenu protégé.

**Réglages —** Durée du fondu (proposition : 0 à 20 s), intensité, respect du tempo original, exclusion de titres ou albums et désactivation instantanée.

**Smart Queue —** Propose un prochain titre cohérent en humeur, énergie et historique, mais respecte l’ordre manuel, les répétitions et les titres exclus.

**Validation —** Tester enchaînements lents/rapides, voix, podcasts exclus, changements manuels, saturation, latence et autonomie ; les modes avancés sont réservés aux sources qui les permettent.

CAHIER DE CONCEPTION / 07

# Smart Import : vidéos et favoris

Transformer une découverte sur un réseau social en une entrée musicale exploitable dans la bibliothèque.

<img src="images/image4.png" style="width:6.68in;height:2.76743in" alt="Figure 4 — Exemple de configuration : 200 favoris à analyser, suivi des tâches et ajout de la version identifiée." />

Figure 4 — Exemple de configuration : 200 favoris à analyser, suivi des tâches et ajout de la version identifiée.

## A. Partager une vidéo

Depuis TikTok, Instagram ou YouTube, l’utilisateur partage un lien ou un fichier autorisé via la feuille de partage iOS, le collage de lien ou le glisser-déposer sur ordinateur. L’application lit les métadonnées accessibles, identifie le morceau, puis propose une version complète depuis une source autorisée. Un lien seul ne donne pas un droit de téléchargement.

**Trois traitements au choix —** Retrouver l’original complet ; extraire le son d’un fichier vidéo autorisé ; isoler la musique et réduire voix/bruits dans un fichier autorisé. En mode automatique, la reconnaissance précède l’extraction ; demander confirmation si plusieurs titres correspondent.

## B. Importer les favoris d’un compte

Connexion officielle ou import d’un export fourni par l’utilisateur. Sélection par source, compte, date et nombre (50, 100, 200, 500 ou tous) ; par défaut, les plus récents si leur ordre est connu. Prévisualisation du volume et de l’espace requis. L’utilisateur peut interrompre, reprendre, exclure des éléments et consulter un bilan détaillé.

**Synchronisation optionnelle —** Importer les nouveaux favoris si l’API et les permissions le permettent ; éviter de réimporter ceux déjà traités. Une limite de 200 porte sur les entrées analysées, pas sur le nombre garanti de morceaux uniques.

**Échecs —** Lien privé, contenu supprimé, musique inconnue, quota ou accès expiré : statut clair, nouvelle tentative contrôlée, recherche manuelle ou conservation du lien.

CAHIER DE CONCEPTION / 08

# Reconnaissance et anti-doublons

L’algorithme privilégie la meilleure version pertinente, sans effacer automatiquement les variantes artistiques.

## Chaîne de décision

| **Étape**        | **Traitement prévu**                                                                                                                                                    |
|------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 1\. Identifier   | Métadonnées normalisées, identifiants de catalogue et empreinte audio si le fichier est accessible légalement.                                                          |
| 2\. Comparer     | Correspondances exactes, extraits, similarité audio et durée ; recherche dans les entrées existantes.                                                                   |
| 3\. Classer      | Original, extrait, remix, sped up, slowed, live, acoustique, instrumental ou version incertaine.                                                                        |
| 4\. Sélectionner | Évaluer intégralité, qualité audio, disponibilité, préférence et fiabilité ; choisir la plus longue version complète lorsque les versions sont réellement équivalentes. |
| 5\. Fusionner    | Regrouper les sources et préserver favoris, dates, playlists et historique. Demander validation en cas d’incertitude.                                                   |

## Exemple illustratif

| **Élément détecté**        | **Durée** | **Décision**              |
|----------------------------|-----------|---------------------------|
| Extrait TikTok             | 0:24      | Regrouper avec l’original |
| Extrait Instagram          | 0:47      | Regrouper avec l’original |
| Version YouTube identifiée | 2:45      | Regrouper si même version |
| Original complet autorisé  | 3:24      | Version de référence      |
| Remix ralenti              | 4:10      | Conserver séparément      |

## Garde-fous

Un morceau plus long peut contenir des silences, une boucle ou des éléments ajoutés : la durée n’est donc jamais le seul critère. Un score de confiance élevé permet le regroupement automatique non destructif ; les cas intermédiaires passent dans une file de révision ; les cas faibles restent séparés. Le seuil sera calibré sur un corpus de test.

Les fichiers ne sont pas effacés par défaut. L’utilisateur peut annuler une fusion, choisir manuellement sa version préférée et retrouver toutes les sources. Les métadonnées éditées manuellement priment sur une suggestion automatique.

CAHIER DE CONCEPTION / 09

# Intégrations et widgets

Une même expérience de base, enrichie par les fonctionnalités propres à chaque système.

<img src="images/image5.png" style="width:6.68in;height:2.48114in" alt="Figure 5 — Maquettes du mini-lecteur flottant, des modules de bureau et des commandes de lecture Apple ; disponibilité selon le système." />

Figure 5 — Maquettes du mini-lecteur flottant, des modules de bureau et des commandes de lecture Apple ; disponibilité selon le système.

| **Plateforme**  | **Fonctionnalités visées**                                                                                                                   |
|-----------------|----------------------------------------------------------------------------------------------------------------------------------------------|
| Windows • V1    | Mini-lecteur toujours au premier plan, zone de notification, raccourcis, commandes multimédias, fenêtres libres redimensionnables.           |
| iOS • V1        | Lecture en arrière-plan, écran verrouillé, commandes média, partage de vidéos/liens, widgets ; Dynamic Island selon les API et règles Apple. |
| macOS • suite   | Barre de menus, widgets, mini-lecteur, interface près de l’encoche simulée par une fenêtre si compatible.                                    |
| Android • suite | MediaSession, service média, widgets redimensionnables, notifications et partage ; Android Auto à valider.                                   |
| Linux • suite   | MPRIS, raccourcis, mini-lecteur et widgets selon GNOME/KDE ; restrictions Wayland à gérer.                                                   |

## Modules personnalisables

Mini-lecteur, pochette, visualiseur audio, paroles, file d’attente, favoris et commandes rapides. Sur ordinateur : ajouter, supprimer, déplacer, redimensionner, épingler ou régler la transparence. Sur mobile : emplacements, tailles, rafraîchissement et interactions imposés par le système ; pas de fenêtre libre arbitraire sur iOS.

Siri, CarPlay, Android Auto et autres intégrations avancées seront évaluées après le lecteur de base. Toute interface externe doit refléter le véritable état de lecture.

CAHIER DE CONCEPTION / 10

# Stockage et synchronisation

Un fonctionnement hybride configurable : local par défaut possible, cloud ou serveur personnel en option.

## Modes de stockage

| **Mode**                | **Comportement**                                                                                                |
|-------------------------|-----------------------------------------------------------------------------------------------------------------|
| Local                   | Fichiers et base sur l’appareil. Aucun compte obligatoire ; sauvegarde manuelle et accès hors ligne.            |
| Cloud                   | Synchroniser les métadonnées, playlists, favoris et préférences ; transfert de fichiers uniquement si autorisé. |
| NAS / serveur personnel | Bibliothèque distante privée, connexion sécurisée, cache local facultatif des fichiers autorisés.               |
| Hybride                 | Choisir par playlist ou appareil les données locales, les fichiers téléchargés et les données synchronisées.    |

## Synchronisation multi-appareils

**État de lecture —** Mémoriser piste, position, file d’attente et réglages ; proposer la reprise sur un autre appareil lorsque la source et les droits le permettent. Pas de lecture simultanée imposée.

**Conflits —** Identifiants stables, journal de modifications, dates et règles par champ. Les changements de playlist concurrents sont fusionnés ou présentés à l’utilisateur ; une suppression accidentelle reste récupérable.

**Sauvegarde —** Export de la bibliothèque et des métadonnées dans un format portable ; restauration testée. Les fichiers protégés ne sont pas inclus dans une sauvegarde non autorisée.

## Confidentialité et sécurité

Connexion OAuth officielle, permissions minimales, révocation des accès, stockage des jetons dans Keychain / coffre système, chiffrement des communications et des données sensibles. Pas de collecte de mot de passe d’un service tiers. Les traitements de reconnaissance sont locaux lorsque possible ; le cloud et le partage d’extraits requièrent une information claire et les droits appropriés.

Prévoir suppression du compte, export des données, politique de confidentialité, réglage des diagnostics facultatifs et suppression des médias temporaires. Évaluer la protection des données (LPD suisse, RGPD si applicable) et les obligations des boutiques avant lancement.

## Gestion des ressources

Afficher espace utilisé, cache, fichiers et données cloud ; politique de conservation configurable, tâches en arrière-plan compatibles avec les contraintes du système, limite de batterie et reprise des opérations interrompues.

CAHIER DE CONCEPTION / 11

# Sources et droits d’accès

La connexion d’un compte, l’accès aux favoris et l’accès à l’audio sont trois capacités distinctes.

| **Source**                | **Intégration envisageable et limites**                                                                                                                                                                                              |
|---------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Fichiers locaux           | Lecture, conversion, analyse et mixage pour les fichiers dont l’usage est autorisé. Base de la V1.                                                                                                                                   |
| Apple Music               | MusicKit : lecture et accès aux données selon permissions, abonnement et plateforme. Ne pas présumer l’accès au PCM, au cache hors ligne ou au remix. \[1\]                                                                          |
| Spotify                   | Métadonnées et fonctions autorisées sous réserve d’accès API. Lecture de musique via la plateforme réservée aux abonnés Premium ; chevauchement, remix et mixage interdits par la politique standard. \[2\]                          |
| YouTube / YouTube Music   | Données et lecteurs autorisés selon API. Pas d’extraction, téléchargement, cache ou lecture vidéo en arrière-plan via API sans autorisation appropriée ; ne pas assimiler YouTube Data API à un accès complet à YouTube Music. \[3\] |
| TikTok                    | Portabilité des favoris via Data Portability API, sous conditions d’accès et consentement ; actuellement EEE / Royaume-Uni (Suisse non incluse). Export de données à étudier. \[4\]                                                  |
| Instagram                 | API principalement axée sur comptes professionnels ; accès général aux favoris personnels non confirmé. Partage de liens et import d’exports à étudier. \[5\]                                                                        |
| Deezer, SoundCloud, Tidal | Étudier API officielles, périmètres, licences, accès commercial, quotas et conditions ; aucune disponibilité garantie.                                                                                                               |

## Stratégie de conception

Un catalogue de capacités par fournisseur détermine les boutons disponibles : connexion, favoris, métadonnées, lecture, hors ligne, analyse et remix. Une fonction non autorisée est désactivée avec une explication et, si possible, une ouverture dans l’application officielle.

Ne jamais contourner les DRM, protections ou limitations d’abonnement. Une licence utilisateur n’équivaut pas automatiquement à une licence d’exploitation commerciale. Toute extraction de vidéo ou séparation de sources exige un contenu et un mode d’accès autorisés. Avant la sortie publique, valider les conditions avec les fournisseurs et un spécialiste du droit applicable.

CAHIER DE CONCEPTION / 12

# Architecture et développement IA

Un noyau partagé multiplateforme, des connecteurs isolés et des modules natifs pour les fonctions propres à chaque appareil.

| **Brique proposée**       | **Rôle**                                                                                                                     |
|---------------------------|------------------------------------------------------------------------------------------------------------------------------|
| Flutter / Dart            | Interface commune, navigation, thèmes, bibliothèque et widgets internes.                                                     |
| Rust + interfaces natives | Moteur audio local : décodage, tampon, mixage, analyse et sorties via adaptateurs. Prototype sur iOS/Windows avant décision. |
| FFmpeg / Chromaprint      | Conversion de fichiers autorisés et empreintes audio ; vérifier licences, performances et compatibilité de distribution.     |
| SQLite                    | Catalogue local : pistes, variantes, sources, playlists, tâches et index de recherche.                                       |
| Swift / Windows natif     | AVAudioSession, commandes média, partage et widgets Apple ; API média Windows et fenêtres flottantes.                        |
| Kotlin / macOS / Linux    | Adaptateurs natifs à développer après V1.                                                                                    |
| Serveur facultatif        | API de synchronisation et stockage autorisé ; Supabase ou serveur indépendant à comparer.                                    |

## Séparation des moteurs

Moteur local : contrôle du signal et AutoRemix. Moteur de services : pilotage des SDK et lecteurs approuvés, sans accéder aux fichiers protégés. Une couche d’orchestration choisit le moteur selon les capacités et ne superpose jamais des sources incompatibles.

## Modèle de données

Track (identité musicale), Version (enregistrement/variante), SourceRef (lien et droits), Asset (fichier autorisé), Playlist et PlaylistItem, AccountConnection, ImportJob, PlaybackState et UserPreferences. Chaque objet possède un identifiant stable ; la provenance et l’état d’accès sont conservés.

## Développer avec l’IA au maximum

Utiliser l’IA pour produire prototypes, composants UI, tests, documentation, revue de code et assistance au débogage. Maintenir un dépôt Git, tâches courtes, branches, CI, tests automatisés et revues humaines. Ne jamais envoyer de secrets ou données d’utilisateurs dans les prompts. Vérifier toutes les dépendances, licences, code généré et performances sur appareils réels.

Prérequis iOS : environnement de compilation Apple (Mac ou CI macOS), signature et tests sur iPhone ; Windows : environnement de build et tests média natifs. La stack reste une recommandation à valider par prototypes.

CAHIER DE CONCEPTION / 13

# Fonctions complémentaires

Des modules optionnels qui enrichissent l’expérience sans rendre le lecteur principal plus complexe.

| **Fonction**   | **Spécification**                                                                                                                               |
|----------------|-------------------------------------------------------------------------------------------------------------------------------------------------|
| Audio Cleaner  | Extraire et nettoyer le son de fichiers vidéo autorisés ; réduire bruit/voix, conserver l’original, écouter un aperçu avant validation.         |
| Music Radar    | Reconnaître un morceau à la demande depuis un extrait autorisé ou le microphone avec consentement ; proposer plusieurs résultats si nécessaire. |
| Smart Lyrics   | Paroles autorisées synchronisées, recherche et mode plein écran ; absence de paroles si aucune source licite.                                   |
| Spatial Audio  | Modes audio spatialisés selon matériel et API ; désactivables, sans promettre la compatibilité universelle.                                     |
| Sleep Mode     | Minuteur, fin de piste ou fin de playlist ; diminution progressive du volume avant arrêt.                                                       |
| Smart Playlist | Listes automatiques par humeur, genre, activité, énergie, durée ou historique ; critères modifiables.                                           |
| Statistiques   | Temps d’écoute, favoris, artistes et tendances personnelles ; traitement local ou synchronisation opt-in.                                       |
| Private Mode   | Aucune obligation de compte pour le local ; options pour désactiver historique, recommandations et télémétrie.                                  |
| Local Backup   | Export/restauration des métadonnées, préférences et fichiers autorisés, avec vérification d’intégrité.                                          |

## Réglages structurés

Compte et sources ; apparence et accessibilité ; audio et AutoRemix ; téléchargement et stockage ; Smart Import et anti-doublons ; synchronisation et sauvegarde ; intégrations et widgets ; confidentialité et diagnostics. Chaque réglage avancé possède une valeur par défaut, une description et un bouton de réinitialisation.

## Expérience grand public

Interface française et anglaise au départ (proposition), architecture prête pour les traductions ; onboarding bref ; erreurs compréhensibles ; assistance intégrée et procédure de signalement. Les notifications d’importation sont configurables et ne perturbent pas l’écoute.

CAHIER DE CONCEPTION / 14

# Feuille de route et validation

Développer d’abord le cœur fiable sur Windows et iOS, puis étendre les intégrations et les plateformes.

| **Phase**             | **Livrables et condition de passage**                                                                                                                            |
|-----------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 0 • Cadrage           | Nom provisoire, maquettes UI, étude des droits, prototype audio local iOS/Windows, test de lecture arrière-plan.                                                 |
| 1 • MVP local         | Bibliothèque, import de fichiers, lecture hors ligne, recherche, playlists, favoris, thèmes, commandes média et mini-lecteur Windows. Tests sur appareils réels. |
| 2 • Intelligence      | Empreintes, anti-doublons non destructifs, import vidéo autorisée, partage de liens, AutoRemix Smooth puis modes avancés.                                        |
| 3 • Connexions        | Connecteurs autorisés, import de favoris par lots, comptes multiples si permis, synchronisation hybride, tests de révocation et quotas.                          |
| 4 • Expérience native | Widgets iOS, fonctions Dynamic Island compatibles, modules bureau, optimisation CPU/batterie, bêta publique.                                                     |
| 5 • Extension         | macOS, Android, Linux ; fonctions supplémentaires, localisation et lancement commercial selon modèle retenu.                                                     |

## Objectifs de validation proposés

Lecture locale continue en mode avion ; contrôle écran verrouillé ; import de 200 entrées sans perte d’état ; fusion annulable ; aucun clip audio saturé lors des transitions ; pas de lecture interdite pour un connecteur ; accès clavier et lecteur d’écran ; restauration de sauvegarde. Mesurer temps de démarrage, fluidité, taux d’identification, faux doublons, énergie et fiabilité des tâches. Les seuils chiffrés seront fixés après prototype.

## Décisions encore ouvertes

> **Décisions prises le 30 novembre 2026 (v1.1)** — voir [decisions.md](decisions.md) :
> nom **FLŌ** et identité de marque ([brand/](../brand/)) ; modèle **gratuit sans publicité** ; **V1 100 % locale** (pas de serveur ni de cloud) ; projet **personnel / apprentissage** dans un premier temps ; pile technique **Flutter + Rust + SQLite + modules natifs** validée ; environnement de build **Mac + iPhone** disponible.

Restent ouvertes : prix éventuel d’options futures, budget serveur (après V1), pays de lancement, sources partenaires prioritaires, qualité audio cible, politique de rétention et choix final du moteur audio. L’interface des mini-lecteurs sera affinée lorsque la photo de référence sera disponible.

Modèle retenu pour la V1 : gratuit, sans publicité. Un abonnement facultatif à la synchronisation pourra être évalué après la V1, sans promesse commerciale avant validation des licences et des coûts.

CAHIER DE CONCEPTION / 15

# Références et conditions

Documentation officielle consultée le 30 novembre 2026. Les conditions et API doivent être revérifiées avant chaque intégration et publication.

**\[1\] Apple — MusicKit  
**https://developer.apple.com/musickit/

**Apple — ApplicationMusicPlayer  
**https://developer.apple.com/documentation/musickit/applicationmusicplayer

**Apple — Playing audio  
**https://developer.apple.com/design/human-interface-guidelines/playing-audio

**\[2\] Spotify — Developer Policy  
**https://developer.spotify.com/policy

**Spotify — Compliance Tips  
**https://developer.spotify.com/compliance-tips

**\[3\] YouTube — Developer Policies  
**https://developers.google.com/youtube/terms/developer-policies

**YouTube — guide de conformité  
**https://developers.google.com/youtube/terms/developer-policies-guide?hl=fr

**\[4\] TikTok — Data Portability API  
**https://developers.tiktok.com/products/data-portability-api/

**TikTok — Data Types  
**https://developers.tiktok.com/docs/en/data-portability-data-types

**\[5\] Meta — Instagram Media Endpoint  
**https://developers.facebook.com/docs/instagram-platform/reference/instagram-media/v21.0/

## Statut de ce document

Ce cahier rassemble les préférences validées et les propositions de conception. Les illustrations sont des maquettes originales, non des captures de produits fonctionnels. Les titres de démonstration, visuels d’album et résultats d’importation sont fictifs. Aucun connecteur ni moteur n’a été implémenté ou testé dans le cadre de ce document. Les technologies, phases et réglages proposés peuvent être ajustés après validation technique et juridique.

Prochaine étape : transformer le cahier en spécifications d’écrans, backlog priorisé et prototype local Windows/iOS, puis vérifier les capacités réelles des sources avant de promettre les fonctions connectées.
