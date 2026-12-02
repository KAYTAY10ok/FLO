# Backlog — FLŌ

Statut : ☑ fait · ◐ partiel · ☐ à faire.

## V1 locale (Windows + iPhone) — implémentée dans `app/`

| Fonction | Statut |
|----------|--------|
| Import de fichiers (MP3, AAC/M4A, FLAC, WAV, Ogg/Opus, AIFF, APE ; son des vidéos MP4/MOV/MKV/WebM), tags et pochettes | ☑ |
| Copier ou référencer ; dossiers suivis (Windows) ; dossier FLŌ dans l'app Fichiers (iOS) ; glisser-déposer (Windows) | ☑ |
| Catalogue SQLite + recherche plein texte sans accents (FTS5) | ☑ |
| Bibliothèque : titres (tri), albums, artistes, playlists, favoris, genres | ☑ |
| Playlists : créer, renommer, réordonner, corbeille de 30 jours | ☑ |
| Listes intelligentes (ajouts récents, plus écoutés, jamais écoutés, pépites oubliées, longs formats) | ☑ |
| Lecteur plein écran, mini-lecteur iPhone, barre de lecture Windows, mini-lecteur Windows toujours au premier plan | ☑ |
| File d'attente : lire ensuite, ajouter, réordonner, retirer ; aléatoire ; répétition | ☑ |
| AutoRemix Smooth (fondu à puissance constante, anti-saturation, de 0 à 20 s, exclusion par titre) / Original sans blanc | ☑ |
| Smart Queue (suite automatique par artiste et genre) | ☑ |
| Égaliseur (8 préréglages), normalisation du volume, limiteur | ☑ |
| Paroles synchronisées `.lrc` / paroles intégrées | ☑ |
| Minuterie de sommeil (durée, fin du titre, fin de la file, avec fondu) | ☑ |
| Thèmes : adaptatif (palette de la pochette), sombre, OLED, clair, verre, système ; intensités ; réduction des animations ; taille du texte | ☑ |
| Doublons non destructifs (variantes remix, live, slowed gardées à part), annulables | ☑ |
| Statistiques locales, Private Mode, effacement de l'historique | ☑ |
| Reprise de la lecture au redémarrage | ☑ |
| Sauvegarde et restauration JSON | ☑ |
| iOS : arrière-plan, écran verrouillé, Centre de contrôle, interruptions (appels), pause au débranchement du casque | ☑ (à tester sur iPhone) |
| Windows : SMTC (touches multimédias), raccourcis clavier | ☑ (à tester sur PC) |
| Interface FR/EN, onboarding | ☑ |
| Icône et logo | ☑ `brand/` |
| Égaliseur personnalisé à 5 bandes | ☑ |
| Listes intelligentes avec règles (genre, artiste, écoutes, dates, durée, tri, limite) | ☑ |
| Playlists M3U : import et export | ☑ |
| Exclure un album entier d'AutoRemix | ☑ |
| Windows : icône dans la zone de notification | ☑ (à tester sur PC) |
| Partager un titre (fichier audio ou texte) ; supprimer réellement le fichier | ☑ |
| Sélection multiple à la création d'une playlist (+ « Ajouter des titres ») | ☑ |
| Limite d'espace (10 Go par défaut, réglable) ; estimation avant import, blocage au-delà, 1 Go toujours libre | ☑ |
| Smart Import : export officiel TikTok / Instagram (N favoris les plus récents), liens collés « À trouver », son des vidéos enregistrées | ☑ |
| iPhone : « Ouvrir avec / Copier vers FLŌ » pour l'audio et la vidéo | ☑ (à tester sur iPhone) |
| iPhone : musique déjà sur l'appareil sans retélécharger ; Apple Music lu par l'app Musique et piloté depuis FLŌ | ☑ (à tester sur iPhone) |
| Windows : utiliser le dossier Musique | ☑ |
| Analyse audio en arrière-plan : tempo et grille, tonalité (Camelot), énergie, intro et outro | ☑ |
| AutoRemix DJ (tempos calés ±8 %, 16 temps sur la grille, 8 si tonalités éloignées), Cinematic (12 à 25 s sur l'outro), Smart (choix par enchaînement) | ☑ |
| Smart Queue : tempo, tonalité et énergie proches | ☑ |
| TikTok : versions communautaires (bass boosted, slowed, ultra slowed, sped up, 8D, remix) toujours gardées à part ; sons favoris lus par titre, une seule entrée par son ; déjà dans FLŌ ou Apple Music = trouvé, sans retéléchargement | ☑ |
| Comptes YouTube (connexion Google) : vidéos aimées proposées avec nom et miniature ; téléchargement sur PC | ☑ |
| TikTok : connexion dans l'app (vraie page TikTok, session gardée) ; sons favoris lus en arrière-plan avec nom et photo de l'auteur ; écoute en ligne (écran éteint, enchaînement) ; hors ligne au curseur (50/100/200/300/tous) selon la place | ☑ (à tester avec un vrai compte) |
| Style sobre inspiré d'Apple Music (neutre, petits arrondis, verre discret) | ☑ |
| Affichage vérifié automatiquement à 9 tailles (petit iPhone → grand écran, texte agrandi) | ☑ `test/layout_test.dart` |
| TikTok : lien audio expiré relu automatiquement ; ajout d'un son par lien | ☑ (à tester avec un vrai compte) |
| Release automatique à chaque nouvelle version fusionnée sur main | ☑ `.github/workflows/auto-release.yml` |
| Publication : release GitHub automatique, paquet Microsoft Store (MSIX), fiche et captures | ☑ voir `docs/publication.md` |

## Tests restant à faire sur appareils réels

- iPhone : `flutter run` depuis le Mac. Vérifier la lecture écran verrouillé pendant 30 min, le mode avion, les AirPods et un appel entrant.
- Windows : `flutter run -d windows`. Vérifier les touches multimédias, le mini-lecteur et l'égaliseur (les filtres libmpv doivent être présents).

## Ensuite (phase 2+)

Empreintes Chromaprint ; connecteurs officiels (MusicKit…) ; macOS et Android.

Bloqués par la signature gratuite iOS (compte Apple payant nécessaire, App Groups) : extension de partage iOS, widgets et Dynamic Island. Contrôle de Spotify : demande un identifiant développeur Spotify.
