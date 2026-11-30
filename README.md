# Tâches et mémos

Application de gestion de tâches et de mémos pour **Windows** et **Android**,
simple dans l'esprit de Microsoft To Do et de Vikunja, avec une **IA locale**
(aucune donnée envoyée à un service d'IA en ligne) et une synchronisation par
fichiers sur un espace que vous contrôlez (SFTP en priorité).

> État : étape 1 terminée (base de l'application, sans synchronisation ni
> IA). Voir la [feuille de route](docs/ARCHITECTURE.md#feuille-de-route).

| Téléphone | PC |
|---|---|
| ![Téléphone](docs/captures/mobile.png) | ![PC](docs/captures/pc.png) |

## Fonctions disponibles

- Tâches et mémos rangés dans des listes, plus une vue « Tout ».
- **Téléphone** : deux onglets en haut, « Tâches » et « Mémos ». On passe de
  l'un à l'autre en touchant l'onglet ou en glissant le doigt.
- **PC** : listes à gauche, tâches au centre, mémos à droite. La colonne des
  mémos peut être masquée.
- Interface **sans couleurs** : la priorité se lit par l'ordre et par du texte.
- Tâche : échéance, importance (aucune, basse, normale, haute), durée estimée,
  note, case à cocher, section « Terminées ».
- Tri des tâches par **priorité** (importance et proximité de l'échéance) ou
  par ordre de création.
- **Liens** plusieurs-à-plusieurs entre tâches et mémos.
  - Menu ⋮ : « Transformer en tâche / mémo » (l'élément change de nature) ou
    « Créer une tâche liée / un mémo lié » (l'original reste, lié au nouveau).
  - « Lier à… » pour relier deux éléments existants.
  - Sur PC : glisser un mémo sur une tâche (ou l'inverse) crée le lien.

## Installer une version de test

Chaque envoi sur la branche `main` construit l'application avec GitHub
Actions (onglet **Actions** du dépôt, puis le dernier passage réussi) :

- `taches-memos-windows` : dossier à décompresser, lancer `taches_memos.exe`.
- `taches-memos-android` : fichier APK à installer sur le téléphone
  (autoriser l'installation d'applications de sources inconnues).

Un tag `vX.Y.Z` publie ces fichiers dans une *Release* GitHub.

## Développer

Prérequis : [Flutter](https://docs.flutter.dev/get-started/install) 3.50 ou
plus récent.

```sh
flutter pub get
flutter test          # tests unitaires et d'interface
flutter run -d windows
flutter run -d <id-du-téléphone>
```

Les captures d'écran de ce fichier se régénèrent avec
`flutter test test_shots --update-goldens`.

## Organisation du code

```
lib/
  model/      Structures de données (tâche, mémo, liste, lien)
  data/       Base SQLite locale
  state/      État de l'application et règles de priorité
  storage/    Interface de stockage commune et connecteurs
  ui/         Écrans (téléphone et PC)
```

L'architecture complète et les étapes suivantes sont décrites dans
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Licence

À définir.
