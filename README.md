# Tâches et mémos

Application de gestion de tâches et de mémos pour **Windows** et **Android**,
simple dans l'esprit de Microsoft To Do et de Vikunja, avec une **IA locale**
(aucune donnée envoyée à un service d'IA en ligne) et une synchronisation par
fichiers sur un espace que vous contrôlez (SFTP en priorité).

> État : étapes 1 à 6 terminées (base, synchronisation SFTP chiffrée,
> import, IA locale sur PC, IA partagée avec Android, connecteurs
> Nextcloud, Google Drive et OneDrive), avec économie d'énergie. Pas encore
> essayé sur un vrai téléphone ni un vrai PC Windows. Voir la
> [feuille de route](docs/ARCHITECTURE.md#feuille-de-route).

| Téléphone | Détail et IA | Compte | PC |
|---|---|---|---|
| ![Téléphone](docs/captures/mobile.png) | ![Détail](docs/captures/detail.png) | ![Compte](docs/captures/compte.png) | ![PC](docs/captures/pc.png) |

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
- **Synchronisation chiffrée** entre le PC et le téléphone, par un stockage
  distant : SFTP (par exemple un hébergement OVH), Nextcloud, Google Drive
  ou OneDrive.
  Voir [Synchroniser](#synchroniser).
- **Interface** : inspirée des applis de tâches et de notes les plus
  soignées (Things, Linear, Apple Notes). Sur PC, trois zones : volet de
  navigation (Tâches, Mémos, listes avec anneau d'avancement, état de la
  synchro, Paramètres), liste centrale aérée, panneau de détail à droite
  (Ctrl+1 : tâches, Ctrl+2 : mémos, Échap : fermer le détail). Police Inter
  fournie avec l'appli, gris chauds, accent vert (ou bleu, au choix dans Paramètres › Apparence), thème clair et
  sombre. Sur téléphone, onglets Tâches / Mémos. Tous les réglages sont
  dans « Paramètres ».
- **Import** (Paramètres › Importer) : texte collé, liste copiée depuis
  Microsoft To Do, ou PDF. L'analyse se fait sur l'appareil, par règles :
  puces et cases à cocher, titres de sections devenus listes, dates en
  français (« demain », « vendredi », « avant le 15/12 », « mar. 3 déc. »),
  importance (« urgent », « pas urgent »), durée (« 30 min », « (2 h) »).
  Un aperçu permet de cocher, décocher, renommer ou changer chaque élément
  en tâche ou mémo avant l'ajout.
- **Dépendances** entre tâches (« Dépend de ») : une tâche qui attend une
  autre tâche non terminée passe après les autres dans le tri par priorité.
  Les cycles sont refusés.
- **IA locale** (menu « IA locale ») : voir [IA locale](#ia-locale).
- **Économie d'énergie** : voir [Énergie](#énergie).

## IA locale

L'IA tourne sur l'appareil (ou sur un PC du réseau local) ; aucune donnée
ne part vers un service en ligne. Sans modèle, l'application fonctionne
avec des règles simples.

- **Suggestions** sur une tâche : échéance, importance, durée estimée et
  dépendances, avec une courte justification. Rien n'est appliqué sans
  validation (« Tout appliquer », une à une, ou « Ignorer »).
- **Menu ⋮** : « Reformuler », « Scinder en étapes » (chaque étape devient
  une tâche qui attend la précédente), « Fusionner avec… » (l'autre élément
  est supprimé, ses liens et dépendances sont repris). Une fenêtre montre
  la proposition avant toute modification.
- **Import** : bouton « Analyser avec l'IA » en plus de l'analyse par règles.

Mise en place sur PC (menu **IA locale**) :

1. Télécharger `llama-server` (projet llama.cpp, archive Windows
   « cpu x64 ») et le modèle *Qwen2.5 3B Instruct* au format `.gguf`
   (`Q4_K_M`).
2. Dans « Moteur », choisir « llama.cpp sur cet ordinateur », indiquer les
   deux fichiers, puis « Enregistrer et tester ».

**PC de référence : Dell Latitude E5490, 8 Go de mémoire** (Intel Core
i5/i7 de 7ᵉ ou 8ᵉ génération « U », 15 W, puce graphique intégrée). L'IA y tourne
sur le processeur seul.

**Modèle unique, le même sur tous les PC** : *Qwen2.5 3B Instruct*, fichier
GGUF `Q4_K_M` (≈ 2 Go, ≈ 2,5 Go de mémoire en marche). Il est choisi pour
tenir sur le PC le plus faible ; les PC plus puissants l'exécutent
simplement plus vite.

Réglages appliqués par l'application : un fil de calcul par cœur physique
(4 sur un Core i5-8250U/8350U, 2 sur un i5-7300U), pas d'usage de la puce
graphique (`-ngl 0`), une requête à la fois, contexte de 4096 jetons (les longs textes importés
sont analysés par morceaux). Avec 8 Go de mémoire, le modèle 3B tient,
mais il vaut mieux fermer les applications gourmandes pendant une longue
analyse ; le modèle est déchargé de la mémoire après 2 minutes
d'inactivité sur batterie (15 sur secteur). Une
suggestion prend quelques secondes ; l'analyse d'un long texte importé peut
prendre plusieurs minutes. Ces durées sont des estimations, pas des mesures
sur ce modèle de PC.

Autre mode : « Serveur local » (un `llama-server` déjà lancé sur ce PC ou
un PC de la maison). Seules les adresses locales sont acceptées
(127.0.0.1, 192.168.x.x, 10.x.x.x, 172.16–31.x.x, noms en `.local` ou
`.lan`).

L'application lance le modèle à la demande et le décharge après
inactivité (voir [Énergie](#énergie)).

Sur **Android** :

- Les suggestions calculées par le PC pour les nouvelles tâches (y compris
  celles créées sur le téléphone) sont synchronisées et s'affichent sur le
  téléphone. Appliquées ou ignorées d'un côté, elles disparaissent de
  l'autre.
- Mode « Serveur local » : le téléphone peut interroger le `llama-server`
  d'un PC de la maison (lancé avec `--host 0.0.0.0`) pour Reformuler,
  Scinder, Fusionner ou demander une suggestion.
- Sans l'un ni l'autre, les règles simples restent actives.
- Pas encore de modèle directement sur le téléphone (voir la feuille de
  route).

## Énergie

- La synchronisation automatique ne tourne qu'au premier plan. En passant
  en arrière-plan, l'application envoie ses dernières modifications, puis
  s'arrête.
- L'intervalle s'adapte : 5 minutes après un changement, puis 10, 20 et
  30 minutes tant que rien ne change. Sur batterie faible (moins de 20 %) ou
  en mode économie, il démarre à 10 minutes et monte jusqu'à 60 minutes.
- L'IA garde des créneaux : à la demande, elle est toujours disponible ; le
  travail de fond (suggestions automatiques) tourne en charge, ou au
  premier plan avec au moins 40 % de batterie. Le modèle est déchargé de la
  mémoire après 2 minutes d'inactivité sur batterie, 15 minutes sur secteur.

## Synchroniser

Menu **Compte et synchronisation** (en bas des listes, ou icône nuage en
haut) :

1. Choisir **SFTP** et saisir le serveur, le port (22), l'utilisateur et le
   mot de passe (ou une clé privée). Pour un hébergement OVH, ce sont les
   identifiants FTP/SFTP de l'espace client.
2. Indiquer le **dossier sur le serveur**, par exemple `taches-memos`. Il
   doit être **hors du dossier public `www`** : l'application refuse `www` et
   `public_html`. Le dossier est créé s'il n'existe pas.
3. Choisir une **phrase secrète** (8 caractères minimum). Elle chiffre les
   données sur l'appareil et n'est jamais envoyée. **Sans elle, les données
   du serveur sont irrécupérables.**
4. **Connecter**. Le premier appareil crée l'espace. Les suivants, avec les
   mêmes réglages et la même phrase secrète, le rejoignent et fusionnent
   leurs données.

La synchronisation se fait ensuite seule : au démarrage, environ 10 secondes
après une modification, et toutes les 5 minutes. L'icône nuage en haut la
lance à la demande et indique l'état.

Ce qui reste sur l'appareil : mot de passe SFTP, clé privée et clé de
chiffrement, dans le stockage sécurisé du système (Keystore sur Android,
DPAPI sur Windows). Ce qui part sur le serveur : `espace.json` (sans secret)
et des fichiers chiffrés `journaux/<appareil>/<numéro>.bin`.

À la première connexion, l'empreinte du serveur est mémorisée. Si elle
change ensuite, la connexion est bloquée par sécurité.

### Autres stockages

| Stockage | Réglages | Statut |
|---|---|---|
| SFTP | serveur, utilisateur, mot de passe ou clé, dossier | principal |
| Nextcloud | adresse (`https://cloud.exemple.fr`), utilisateur, **mot de passe d'application**, dossier | disponible |
| Google Drive | bouton « Se connecter à Google », dossier | test |
| OneDrive | bouton « Se connecter à Microsoft », dossier | test |

Dans tous les cas, les données sont chiffrées sur l'appareil avec la phrase
secrète avant l'envoi.

- **Nextcloud** : le mot de passe d'application se crée dans Nextcloud,
  Paramètres personnels › Sécurité. Toute adresse WebDAV complète
  (contenant `/remote.php/` ou `/dav`) est aussi acceptée.
- **Google Drive** : accès limité aux fichiers créés par l'application
  (dossier `taches-memos` visible dans le Drive).
- **OneDrive** : accès limité au dossier de l'application
  (« Applications » dans OneDrive).
- Google Drive et OneDrive demandent un **identifiant d'application**,
  créé une fois par le mainteneur (Google Cloud Console, type « Application
  de bureau » ; Microsoft Entra, plateforme « Applications mobiles et de
  bureau » avec la redirection `http://127.0.0.1`, à ajouter dans le
  manifeste si le portail la refuse). Il est fourni à la compilation et
  n'est pas dans le dépôt :
  `flutter build windows --dart-define=ONEDRIVE_CLIENT_ID=… --dart-define=GOOGLE_CLIENT_ID=… --dart-define=GOOGLE_CLIENT_SECRET=…`.
  Sur GitHub, les secrets du même nom sont utilisés par les builds. Sans
  identifiant, ces deux choix sont grisés. En statut « test » chez Google,
  seuls les comptes ajoutés comme testeurs peuvent se connecter, et la
  connexion est à refaire tous les 7 jours.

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

Pour compiler sous Windows :

- Visual Studio 2022 (ou ses Build Tools) avec la charge « Développement
  Desktop en C++ » **et le composant « ATL C++ »**
  (`Microsoft.VisualStudio.Component.VC.ATL`, exigé par
  `flutter_secure_storage`) ;
- le **Mode développeur** de Windows activé (Paramètres › Espace
  développeurs), nécessaire aux plugins Flutter.

```sh
flutter pub get
flutter test          # tests unitaires et d'interface
flutter run -d windows
flutter run -d <id-du-téléphone>
```

Les tests du connecteur SFTP utilisent un vrai serveur et sont ignorés sans
les variables `SFTP_TEST_HOST`, `SFTP_TEST_PORT`, `SFTP_TEST_USER`,
`SFTP_TEST_PASSWORD` (et facultativement `SFTP_TEST_KEY_FILE`,
`SFTP_TEST_ROOT`). GitHub Actions les lance avec un serveur SFTP jetable.

Les captures d'écran de ce fichier se régénèrent avec
`flutter test test_shots --update-goldens`.

## Organisation du code

```
lib/
  model/      Structures de données (tâche, mémo, liste, lien)
  data/       Base SQLite locale
  state/      État de l'application et règles de priorité
  storage/    Interface de stockage commune et connecteurs (dossier, SFTP,
              WebDAV/Nextcloud, OneDrive, Google Drive, connexion OAuth)
  sync/       Chiffrement, espace, moteur de synchronisation, compte
  import/     Analyse de texte, dates en français, extraction PDF
  energy/     Règles d'économie d'énergie et suivi de la batterie
  ai/         Moteur d'IA local (llama.cpp), assistant, file de suggestions
  ui/         Écrans (téléphone et PC)
```

L'architecture complète et les étapes suivantes sont décrites dans
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Licence

GNU General Public License v3.0 (GPL-3.0), voir [LICENSE](LICENSE). Le
logiciel peut être utilisé, modifié et redistribué ; les versions
modifiées distribuées doivent rester sous la même licence, avec leur code
source. Les modèles d'IA ne sont pas inclus et ont leur propre licence.
