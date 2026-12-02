# Journal des décisions — FLŌ

Chaque décision est datée. Une décision remplacée reste dans le journal, barrée, avec un renvoi vers celle qui la remplace.

| # | Date | Décision | Conséquence |
|---|------|----------|-------------|
| D1 | 2026-11-30 | Nom commercial : **FLŌ** (macron sur le O). Graphie ASCII : `FLO` / `flo` pour les identifiants techniques. | Bundle ID provisoire `app.flo.music`, package Dart `flo`. Vérifier la disponibilité de la marque et des noms dans les stores avant publication. |
| D2 | 2026-11-30 | Modèle économique : **gratuit, sans publicité**. | Aucun SDK publicitaire ni de traçage. Les coûts serveur doivent rester nuls en V1. |
| D3 | 2026-11-30 | **V1 100 % locale** : aucun serveur, aucun cloud, aucun compte FLŌ. | Le mode de stockage « Local » est le seul actif. Les modes Cloud, NAS et Hybride restent dans l'architecture (interfaces), mais pas dans l'UI. |
| D4 | 2026-11-30 | Statut : **projet personnel / apprentissage**. Publication sur les stores visée ensuite. | Itérations rapides. Le dépôt Git sert de stockage central et de point de téléchargement des builds (artefacts de CI) avant la publication. |
| D5 | 2026-11-30 | Pile : **Flutter/Dart** (UI) + **SQLite** (catalogue) + **media_kit/libmpv** (lecture, tous formats) + intégrations natives (audio_service iOS, SMTC Windows). Analyse audio (tempo, tonalité, énergie) en **Dart** dans un isolate, sur du PCM décodé par libmpv : pas de dépendance native en plus. | La lecture passe par l'interface `Deck` (`app/lib/player/deck.dart`) : le moteur Rust pourra la remplacer sans toucher à l'UI. |
| D6 | 2026-11-30 | Matériel : **Mac + iPhone** disponibles. | Builds iOS signés localement avec Xcode. La CI produit des builds non signés pour vérification. |
| D7 | 2026-11-30 | Priorité : l'app et ses fonctionnalités sur **Windows et iPhone**. La publication et la gestion (stores, CI de release) sont reportées. | Pas de dossier `store/` pour l'instant. |

## Questions encore ouvertes

- Pays de lancement : Suisse en priorité ? (À trancher avant la publication, pour la LPD, le RGPD et la disponibilité dans les stores.)
- Sources partenaires prioritaires, après la V1.
- Qualité audio cible pour les téléchargements, après la V1.
- Politique de rétention des médias temporaires (proposition : 7 jours).
- Moteur audio définitif : `just_audio` ou Rust natif, à décider après le prototype de phase 0.
- Photo de référence du mini-lecteur, pour affiner l'UI.
