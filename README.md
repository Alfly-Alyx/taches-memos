# Tâches et mémos

*[English version](README.en.md)*

Application de gestion de tâches et de mémos pour **Windows** et **Android**,
simple dans l'esprit de Microsoft To Do et de Vikunja, avec une **IA intégrée**
(aucune donnée envoyée à un service d'IA en ligne, aucun logiciel
externe) et une synchronisation par fichiers sur un espace que vous contrôlez (SFTP en priorité).

> **Préversion.** Il n'y a pas encore de version 1.0 : toutes les versions
> publiées sont des versions de test (suffixe `-test`, dernière en date
> [v0.3.10-test](https://github.com/Alfly-Alyx/taches-memos/releases)).
> L'application fonctionne, mais elle est encore en développement : le
> format de synchronisation peut changer d'une version à l'autre, et les
> connecteurs Google Drive et OneDrive sont en statut « test ». Gardez une
> copie de ce qui est important.

> État : étapes 1 à 6 terminées (base, synchronisation SFTP chiffrée,
> import, IA intégrée sur PC et Android, connecteurs FTPS, WebDAV,
> Nextcloud, Google Drive et OneDrive), avec économie d'énergie. L'IA
> intégrée a été mesurée sur un Pixel 8 (qualité, vitesse, batterie) et sur
> PC : voir [Mesures](#mesures). Voir aussi la
> [feuille de route](docs/ARCHITECTURE.md#feuille-de-route).

| Téléphone | Détail et IA | Compte | PC |
|---|---|---|---|
| ![Téléphone](docs/captures/mobile.png) | ![Détail](docs/captures/detail.png) | ![Compte](docs/captures/compte.png) | ![PC](docs/captures/pc.png) |

## Fonctions disponibles

- Interface en **français ou en anglais**, selon la langue du système.
- Tâches et mémos rangés dans des listes, plus une vue « Tout ». Chaque
  élément est une **carte** (fond légèrement teinté, coins arrondis).
- **Téléphone** : deux onglets en haut, « Tâches » et « Mémos ». On passe de
  l'un à l'autre en touchant l'onglet ou en glissant le doigt.
- **PC** : trois zones (volet de navigation, liste, détail). La liste montre
  les tâches ou les mémos, jamais les deux côte à côte.
- Interface **sans couleurs** : la priorité se lit par l'ordre et par du
  texte (seule « Importance haute » est écrite en rouge).
- Tâche : échéance, importance (aucune, basse, normale, haute), durée estimée,
  note, case à cocher, étapes (visibles et cochables dans la liste),
  section « Terminées ».
- Vue **« Planifié »** (menu des listes) : les tâches qui ont une
  échéance, toutes listes confondues, regroupées en « En retard »,
  « Aujourd'hui », « Demain », « Cette semaine » et « Plus tard », avec un
  filtre pour n'afficher qu'une période.
- Tri des tâches par **priorité** (importance et proximité de l'échéance) ou
  par ordre de création.
- **Sélection multiple** comme dans l'Explorateur Windows : Ctrl+clic,
  Maj+clic (plage), Ctrl+A, Échap, Suppr ; pour commencer sans clavier,
  appui long ou, sur PC, clic droit › « Sélectionner », puis simples clics
  ou appuis pour ajouter. La barre s'affiche par-dessus la liste :
  échéance, importance, étapes, mémo lié, liste (appliqués par
  « Valider »), terminer (plusieurs tâches), supprimer, et menu ⋮ quand un
  seul élément est choisi.
- **Menu rapide** : clic droit (PC), pour changer échéance, importance,
  durée et liste sans ouvrir la fiche.
- **Suppression annulable** : « Annuler » pendant 8 secondes.
- **Liens** plusieurs-à-plusieurs entre tâches et mémos.
  - Menu ⋮ : « Transformer en tâche / mémo » (l'élément change de nature) ou
    « Créer une tâche liée / un mémo lié » (l'original reste, lié au nouveau).
  - « Lier à… » pour relier deux éléments existants.
- **Synchronisation chiffrée** entre le PC et le téléphone, par un stockage
  distant : SFTP (par exemple un hébergement OVH), Nextcloud, Google Drive
  ou OneDrive.
  Voir [Synchroniser](#synchroniser).
- **Services de tâches** : CalDAV (Nextcloud), Vikunja, Todoist et Microsoft
  To Do, seuls, combinés dans une seule liste ou clonés. Voir
  [Plusieurs supports](#plusieurs-supports).
- **Interface** : inspirée des applis de tâches et de notes les plus
  soignées (Things, Linear, Apple Notes). Sur PC, trois zones : volet de
  navigation (Tâches, Mémos, listes avec anneau d'avancement, état de la
  synchro, Paramètres), liste centrale aérée, panneau de détail à droite
  (Ctrl+1 : tâches, Ctrl+2 : mémos, Échap : fermer le détail). Police Inter
  fournie avec l'appli, gris chauds, accent vert (ou bleu, au choix dans Paramètres › Apparence), thème clair et
  sombre. Sur téléphone, onglets Tâches / Mémos. Tous les réglages sont
  dans « Paramètres ».
- **Import** (Paramètres › Importer) :
  - **« Importer depuis Microsoft To Do »** : dans To Do, « Imprimer la
    liste » vers une imprimante PDF, puis ouvrir ce PDF dans l'appli
    (plusieurs listes à la fois possibles). La connexion directe au compte
    Microsoft n'existe que dans une version munie d'un identifiant
    d'application (voir [Autres stockages](#autres-stockages)), ce qui
    n'est pas le cas des versions publiées ;
  - texte collé (notes, e-mail, copie de la fenêtre To Do) ou fichiers
    (PDF, Word, LibreOffice, texte, page web, tableau CSV, calendrier), ou
    l'export d'un autre logiciel : Todoist, TickTick et Asana (CSV), Google
    Tasks, Trello et Tasks.org (JSON), Vikunja (ZIP). Une copie
    de To Do est reconnue (noms de vues ignorés, case à cocher copiée comme
    « K » retirée, listes gardées). Sinon, l'analyse se fait par règles :
  puces et cases à cocher, titres de sections devenus listes, dates en
  français (« demain », « vendredi », « avant le 15/12 », « mar. 3 déc. »),
  importance (« urgent », « pas urgent »), durée (« 30 min », « (2 h) »).
  Un aperçu permet de cocher, décocher (« Tout cocher », Maj+clic pour une
  plage), renommer ou changer chaque élément en tâche ou mémo avant
  l'ajout. L'import ne devine ni échéance ni importance : seules celles
  écrites dans le texte sont gardées, l'IA propose le reste ensuite.
- **Dépendances** entre tâches (« Attend une autre tâche ») : une tâche qui attend une
  autre tâche non terminée passe après les autres dans le tri par priorité.
  Les cycles sont refusés.
- **Étapes** (sous-tâches) dans une tâche : ajouter, cocher, renommer,
  réordonner, supprimer ; avancement « 2/5 » dans la liste. Synchronisées
  avec la tâche.
- **Filtre** en haut de la liste : mot-clé (titre et texte, sans tenir
  compte des accents) et niveaux d'importance, combinables. Sur téléphone,
  loupe dans la barre du haut.
- **IA intégrée** : voir [IA intégrée](#ia-intégrée).
- **Économie d'énergie** : voir [Énergie](#énergie).

## IA intégrée

L'IA fait partie de l'application : le moteur [llama.cpp](https://github.com/ggml-org/llama.cpp)
est compilé dedans (extension `packages/llama_embarque`, appelée par FFI).
Aucun logiciel externe à installer, aucune donnée envoyée en ligne. Sans
modèle, l'application fonctionne avec des règles simples.

- **Priorisation automatique** : pour chaque tâche ouverte, l'IA remplit
  elle-même l'échéance (tirée du texte s'il en donne une, sinon estimée
  selon le genre de tâche, jamais passée, à 90 jours au plus), l'importance
  et la durée laissées vides ; le tri « Priorité » en découle. Ce que
  l'utilisateur a rempli n'est jamais remplacé. L'IA pose aussi elle-même
  les dépendances qu'elle trouve.
- **Suggestions** à la demande sur une tâche (« Proposer ») : échéance,
  importance, durée estimée et dépendances, avec une courte justification,
  à appliquer une à une ou en entier.
- **Menu ⋮** : « Reformuler », « Proposer des étapes » (ajoutées aux
  étapes de la tâche), « Scinder en plusieurs tâches » (de vraies
  tâches séparées), « Fusionner avec… » (l'autre élément
  est supprimé, ses liens et dépendances sont repris). Une fenêtre montre
  la proposition avant toute modification.
- **Import** : bouton « Analyser avec l'IA » en plus de l'analyse par règles.
  Le texte est lu par parties de 15 lignes au plus (avancement affiché,
  bouton « Arrêter »), pour qu'aucune tâche ne soit perdue dans une longue
  liste.
- Les réponses du modèle sont contraintes par une grammaire (dérivée du
  schéma JSON attendu) : elles se lisent toujours.

**Modèle** : *Qwen3.5 4B*, fichier GGUF `Q4_K_M` (≈ 2,7 Go, licence
Apache-2.0 ; ≈ 4,6 Go de mémoire au maximum sur PC, 3,3 Go sur Android),
le même sur tous les appareils. Il a été choisi après comparaison avec
Qwen2.5 3B, Qwen3.5 2B et Gemma 4 E2B/E4B sur le PC cible et un téléphone
(`test_mesures/banc_main.dart`). Il n'est
pas dans l'installateur : **l'application le télécharge à son premier
lancement**, sur PC comme sur Android, avec une barre de progression en
haut de la liste. Sur Android, ce téléchargement automatique n'a lieu
qu'en Wi-Fi (connexion non facturée au volume) ; sur données mobiles, il
se lance avec le bouton « Télécharger » de Paramètres › IA intégrée. Le téléchargement vient directement de Hugging Face
(sans compte), reprend après une coupure et n'est accepté qu'après
vérification de son empreinte SHA-256. L'IA se met ensuite en marche
d'elle-même.

**Paramètres › IA intégrée** : état du modèle (pause, reprise,
suppression), IA activée ou non, suggestions automatiques, fils de calcul,
et **« Tester l'IA »**, qui mesure sur l'appareil le temps de chargement,
le temps de réponse, la vitesse (jetons par seconde) et la mémoire
utilisée.

**PC de référence : Dell Latitude E5490, 8 Go de mémoire** (Intel Core
i5/i7 de 8ᵉ génération « U », sans carte graphique). Calcul sur le
processeur seul (AVX2), un fil par cœur physique en **priorité basse**
(l'ordinateur reste utilisable pendant un calcul), une demande à la fois,
contexte de 4096 jetons (les longs textes importés sont analysés par
morceaux). Le modèle est chargé à la demande et déchargé après 2 minutes
d'inactivité sur batterie (15 sur secteur).

**Téléphone** : 64 bits (arm64), processeur ARMv8.2 (instructions
dotprod et fp16) ; 6 Go de mémoire au minimum, 8 Go conseillés. Sinon,
l'IA est indiquée indisponible avec la raison ; tâches et mémos
fonctionnent. Les suggestions calculées sur un autre appareil arrivent aussi
par la synchronisation (utile sur un téléphone trop juste).

### Mesures

Mesures faites avec le modèle Qwen3.5 4B, sur de vrais appareils :

- **Qualité** (banc `test_mesures/banc_qualite.dart`, 54 tâches en
  français : suggestions, tâches réalistes et cas de contrôle ajoutés
  avant tout réglage) : 99 à 100 % des réponses jugées justes sur un
  Pixel 8 (versions 0.2.10 et 0.2.11, décembre 2026).
- **Vitesse sur Pixel 8** : environ 25 à 30 secondes par tâche analysée,
  5 à 6,5 jetons par seconde, écran allumé ou éteint ; chargement du
  modèle 6 à 9 secondes.
- **Batterie sur Pixel 8** : environ 0,2 % de batterie par tâche analysée
  (version 0.2.12) ; aucune consommation relevée en dehors des calculs.
  L'appli affichée sans calcul consomme environ 57 mA.
- **PC** (Dell Latitude E5490, processeur seul) : 4,8 jetons par seconde,
  4,6 Go de mémoire au maximum, une suggestion en 20 secondes environ
  (mesures du 5 décembre 2026, avec une consigne plus ancienne que
  l'actuelle). Le banc de qualité de l'époque (20 cas) y donnait 85 %.

Mesures sans interface sur un PC :
`flutter test test_mesures/mesure_ia_test.dart` avec
`LLAMA_EMBARQUE_LIB` (bibliothèque compilée) et `MODELE_DIR` (dossier du
modèle, téléchargé s'il manque).

## Énergie

- La synchronisation automatique ne tourne qu'au premier plan. En passant
  en arrière-plan, l'application envoie ses dernières modifications, puis
  s'arrête.
- L'intervalle s'adapte : 5 minutes après un changement, puis 10, 20 et
  30 minutes tant que rien ne change. Sur batterie faible (moins de 20 %) ou
  en mode économie, il démarre à 10 minutes et monte jusqu'à 60 minutes.
- L'IA garde des créneaux : à la demande, elle est toujours disponible ; le
  travail de fond (suggestions automatiques) tourne en charge, ou sur batterie à
  partir de 20 %, même écran verrouillé. Le modèle est déchargé de la
  mémoire après 2 minutes d'inactivité sur batterie, 15 minutes sur secteur.

## Synchroniser

Menu **Compte et synchronisation** (en bas des listes, ou icône nuage en
haut) :

1. Saisir son **pseudo**. Plusieurs personnes (une famille) peuvent
   partager le même serveur : chacune a ses tâches et mémos dans
   `personnes/<pseudo>/`. Utiliser le même pseudo sur tous ses appareils ;
   majuscules et accents ne comptent pas (« Alyx » = « alyx »).
2. Choisir **SFTP** et saisir le serveur, le port (22), l'utilisateur et le
   mot de passe (ou une clé privée). Pour un hébergement OVH, ce sont les
   identifiants FTP/SFTP de l'espace client, et le serveur est
   `ftp.clusterXXX.hosting.ovh.net` (sans `https://`, et pas l'adresse
   net2ftp). Une adresse collée avec `https://`, un port ou un `/` est
   nettoyée toute seule.
3. Le **dossier sur le serveur** n'est pas modifiable : c'est toujours
   `taches-memos`, à la racine de l'espace, hors du dossier public `www`. Il
   est créé s'il n'existe pas.
4. **Connecter**. Le premier appareil crée l'espace. Les suivants, avec le
   même pseudo et les mêmes réglages, le rejoignent et fusionnent leurs
   données.

Le chiffrement est automatique : rien d'autre à saisir. La clé de l'espace
est tirée au hasard, puis rangée dans `espace.json`, verrouillée par une
clé dérivée du mot de passe SFTP (ou de la clé privée). Elle protège les
données contre quelqu'un qui voit les fichiers sans avoir l'accès SFTP
(sauvegarde, dossier exposé par erreur), **pas** contre quelqu'un qui a cet
accès : des personnes qui partagent le même accès SFTP peuvent techniquement
lire les données les unes des autres.

Si le mot de passe du serveur change, utiliser **Modifier le mot de passe**
sur chaque appareil : la clé est reverrouillée, sans perte de données. Pour
Nextcloud, utiliser le même mot de passe d'application sur tous ses
appareils. Google Drive et OneDrive n'ont pas de secret commun aux
appareils : le chiffrement n'y ajoute rien à la protection du compte.

La synchronisation se fait ensuite seule : au démarrage, environ 10 secondes
après une modification, puis à intervalle régulier (5 à 30 minutes, voir
[Énergie](#énergie)). L'icône nuage en haut la
lance à la demande et indique l'état.

Ce qui reste sur l'appareil : mot de passe SFTP, clé privée et clé de
chiffrement, dans le stockage sécurisé du système (Keystore sur Android,
DPAPI sur Windows). Ce qui part sur le serveur, dans
`personnes/<pseudo>/` : `espace.json` (clé verrouillée) et des fichiers
chiffrés `journaux/<appareil>/<numéro>.bin`.

À la première connexion, l'empreinte du serveur est mémorisée. Si elle
change ensuite, la connexion est bloquée par sécurité.

### Autres stockages

| Stockage | Réglages | Statut |
|---|---|---|
| SFTP | serveur, utilisateur, mot de passe ou clé, dossier | principal |
| FTPS | serveur, port (21 explicite, 990 implicite), utilisateur, mot de passe, dossier | disponible |
| Nextcloud | adresse (`https://cloud.exemple.fr`), utilisateur, **mot de passe d'application**, dossier | disponible |
| WebDAV | adresse WebDAV complète, utilisateur, mot de passe, dossier | disponible |
| Google Drive | bouton « Se connecter à Google », dossier | test |
| OneDrive | bouton « Se connecter à Microsoft », dossier | test |

Dans tous les cas, les données sont chiffrées sur l'appareil avant l'envoi.

- **Nextcloud** : le mot de passe d'application se crée dans Nextcloud,
  Paramètres personnels › Sécurité. Toute adresse WebDAV complète
  (contenant `/remote.php/` ou `/dav`) est aussi acceptée.
- **FTPS** (FTP chiffré par TLS, commandes et données) : mode explicite
  (AUTH TLS, port 21) ou implicite (port 990), mode passif. OVH Perso ne
  propose pas FTPS : y utiliser SFTP. Limite : l'application ne sait pas
  reprendre la session TLS sur les transferts ; un serveur qui l'exige
  (vsftpd `require_ssl_reuse=YES`, ProFTPD, FileZilla Server par défaut)
  est refusé avec un message qui explique quoi changer. Testé avec vsftpd
  et pyftpdlib.
- **WebDAV** : tout serveur WebDAV (NAS, hébergeur, Apache, nginx…), avec
  son adresse WebDAV complète, utilisée telle quelle. Préférer une adresse
  en `https`.
- **Certificat auto-signé** (FTPS, WebDAV, Nextcloud, par exemple sur un
  NAS) : l'application montre son empreinte SHA-256 et demande s'il faut lui
  faire confiance. L'empreinte est mémorisée ; un certificat différent est
  ensuite refusé.
- **Google Drive** : accès limité aux fichiers créés par l'application
  (dossier `taches-memos` visible dans le Drive).
- **OneDrive** : accès limité au dossier de l'application
  (« Applications » dans OneDrive).
- Google Drive, OneDrive et l'import Microsoft To Do demandent un
  **identifiant d'application** (pas à pas :
  [docs/IDENTIFIANTS-APPLICATION.md](docs/IDENTIFIANTS-APPLICATION.md)). Il
  se saisit dans l'appli, ou se donne à la compilation, et n'est pas dans le
  dépôt :
  `flutter build windows --dart-define=ONEDRIVE_CLIENT_ID=… --dart-define=GOOGLE_CLIENT_ID=… --dart-define=GOOGLE_CLIENT_SECRET=…`.
  Les versions publiées pour l'instant n'en ont pas : l'appli le demande. En statut « test » chez Google,
  seuls les comptes ajoutés comme testeurs peuvent se connecter, et la
  connexion est à refaire tous les 7 jours.

### Plusieurs supports

« Ajouter un support » (Compte et synchronisation) connecte, en plus ou à la
place du stockage, un **service de tâches** ou un second stockage :

| Service | Réglages | Essais |
|---|---|---|
| CalDAV (Nextcloud Tasks, agenda Thunderbird placé sur un serveur) | adresse, utilisateur, mot de passe | serveur réel Radicale 3.9 ; Nextcloud pas encore essayé |
| Vikunja | adresse, jeton d'API | serveur réel Vikunja 1.1 |
| Todoist | jeton d'API | simulateur seulement (« test ») |
| Microsoft To Do | compte Microsoft et identifiant d'application | simulateur seulement (« test ») |

Avec plusieurs supports, deux modes :

- **Combiné** (par défaut) : les tâches de tous les supports sont dans une
  seule liste. Le support d'une nouvelle tâche se choisit au bout du champ
  « Nouvelle tâche » ; celui d'une tâche existante, par sa pastille.
- **Cloné** : toutes les tâches sont dans tous les supports. Une création,
  une modification ou une suppression est faite partout.

À savoir :

- Un service de tâches **peut lire** les tâches qu'il reçoit : elles n'y sont
  pas chiffrées. Les mémos n'y sont jamais envoyés.
- S'il y a un stockage principal, il garde une copie chiffrée de toutes les
  tâches, pour que tous les appareils les aient.
- Sont échangés : titre, note, échéance (le jour), importance, état, liste et
  étapes. La durée, les liens et les dépendances restent dans l'appli.
- Les tâches déjà terminées ne sont pas copiées à la connexion.
- Si plus de 10 tâches, et plus de la moitié, disparaissent d'un service d'un
  coup, elles sont gardées jusqu'à confirmation.

## Installer une version de test

Les versions de test sont dans les
[Releases](https://github.com/Alfly-Alyx/taches-memos/releases) du dépôt.
Elles sont compilées par le mainteneur. Le dépôt contient un workflow
GitHub Actions (`.github/workflows/build.yml`), qui n'est pas activé sur ce
dépôt pour l'instant.

Avec ce workflow, une étiquette `vX.Y.Z` (ou `vX.Y.Z-test` pour une version de test) crée une
*Release* GitHub avec l'installateur Windows, le zip, l'APK Android et
`SHA256SUMS.txt`. La version de l'appli est celle de l'étiquette.

L'installateur Windows installe l'appli **pour tous les utilisateurs dans
Program Files** (droits d'administrateur demandés). Une ancienne
installation dans `%LOCALAPPDATA%\Programs\TachesMemos` est retirée
automatiquement ; les données restent dans `%APPDATA%\fr.alyx\taches_memos`.

## Journal d'utilisation

L'appli tient un journal local de son fonctionnement, pour mesurer la
batterie et la vitesse de l'IA sur la durée (les statistiques d'Android
repartent à zéro après une charge complète ou un redémarrage). Il ne
contient : début et fin de chaque analyse par l'IA (durée, temps
processeur, jetons, batterie, température, courant, état thermique, en
charge ou non, appli affichée ou non), ce que l'IA a proposé pour chaque
tâche (titre, échéance, importance, durée, explication) et les corrections
faites ensuite, les actions (créer, modifier, terminer, supprimer, importer,
chercher, filtrer), les écrans ouverts, les erreurs, le temps de démarrage,
la fluidité de l'affichage, les synchronisations, le téléchargement du
modèle et les recherches de mise à jour. Les titres des tâches y figurent,
ainsi que la note des tâches analysées par l'IA (versions de test) ; le fichier reste sur l'appareil, rien n'est envoyé.

- Android : `/sdcard/Android/data/fr.alyx.taches_memos/files/journal/utilisation.jsonl`
  (`adb pull`, puis `adb shell rm` pour repartir de zéro).
- Windows : `journal\utilisation.jsonl` dans le dossier de données de l'appli.

Il repart à zéro à chaque nouvelle version ; au-delà de 50 Mo, la moitié la
plus ancienne est retirée.

## Mises à jour

L'appli consulte les *Releases* du dépôt (sans compte, une seule requête) :
sous Windows au lancement puis toutes les 12 heures ; sous Android quand
elle est affichée, au plus une fois par heure. Toute release dont le numéro
est plus grand que celui de l'appli est proposée, version de test comprise.
Le fichier téléchargé est vérifié avec `SHA256SUMS.txt` avant l'installation.

- **Windows** : l'installateur est téléchargé en arrière-plan. Un bandeau
  propose « Redémarrer et installer » : l'appli se ferme, Windows demande
  l'autorisation d'installer, l'installation se fait sans autre question et
  l'appli se relance.
- **Android** : un bandeau propose « Mettre à jour ». L'APK est téléchargé,
  puis Android demande la confirmation (obligatoire pour une appli hors
  Play Store). La première fois, Android demande d'autoriser l'installation
  depuis cette appli.

Paramètres › À propos › « Rechercher » lance une recherche tout de suite.

Pour qu'Android accepte une mise à jour, chaque APK doit être signé avec
**la même clé**. Les builds de release la prennent dans quatre secrets du
dépôt : `ANDROID_KEYSTORE_BASE64` (fichier `.jks` en base64),
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` et `ANDROID_KEY_PASSWORD`.
En local, un fichier `android/key.properties` (ignoré par git) peut donner
`storeFile`, `storePassword`, `keyAlias` et `keyPassword`. Sans clé, l'APK
est signé avec la clé de débogage et ne peut pas mettre à jour une version
signée autrement. Garder une sauvegarde de la clé : la perdre oblige à
désinstaller l'appli pour passer à la version suivante.
Changement de clé et version Google Play :
[docs/GOOGLE-PLAY.md](docs/GOOGLE-PLAY.md).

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

macOS et iOS : un Mac à puce Apple, Xcode et CMake, après
`flutter config --enable-macos-arm64-only`. Sans Mac, la compilation
« macOS et iOS » de GitHub Actions (`.github/workflows/apple.yml`) se lance
à la main. L'IA y utilise la puce graphique (Metal) ; sur iPhone, elle
demande 8 Go de mémoire (iPhone 15 Pro, 16 et plus récents) et ne travaille
qu'appli ouverte. Pas encore de rappels ni de mise à jour intégrée sur ces
deux systèmes.

Les tests du connecteur SFTP utilisent un vrai serveur et sont ignorés sans
les variables `SFTP_TEST_HOST`, `SFTP_TEST_PORT`, `SFTP_TEST_USER`,
`SFTP_TEST_PASSWORD` (et facultativement `SFTP_TEST_KEY_FILE`,
`SFTP_TEST_ROOT`). GitHub Actions les lance avec un serveur SFTP jetable.
De même pour FTPS (`FTPS_TEST_HOST`, `FTPS_TEST_PORT`, `FTPS_TEST_USER`,
`FTPS_TEST_PASSWORD`, `FTPS_TEST_CERT`, voir `test/ftps_backend_test.dart`)
et WebDAV (`WEBDAV_GENERIC_URL`…, voir `test/webdav_generic_test.dart`).

Les captures d'écran de ce fichier se régénèrent avec
`flutter test test_shots --update-goldens`.

## Organisation du code

```
lib/
  model/      Structures de données (tâche, mémo, liste, lien)
  data/       Base SQLite locale
  state/      État de l'application et règles de priorité
  storage/    Interface de stockage commune et connecteurs (dossier, SFTP,
              FTPS, WebDAV/Nextcloud, OneDrive, Google Drive, connexion OAuth)
  services/   Services de tâches (CalDAV, Todoist, Vikunja, Microsoft To Do)
  sync/       Chiffrement, espace, moteur de synchronisation, compte,
              supports et modes combiné ou cloné
  import/     Analyse de texte, copie et API Microsoft To Do, dates en
              français, extraction PDF
  l10n/       Langue de l'interface : tr('texte français') et traduction
              anglaise (en.dart)
  energy/     Règles d'économie d'énergie et suivi de la batterie
  ai/         IA intégrée (moteur, grammaire, téléchargement du modèle),
              assistant, file de suggestions
  update/     Mises à jour depuis les Releases GitHub
  ui/         Écrans (téléphone et PC)
packages/
  llama_embarque/  llama.cpp compilé dans l'appli (C + FFI)
```

L'architecture complète et les étapes suivantes sont décrites dans
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Licence

GNU General Public License v3.0 (GPL-3.0), voir [LICENSE](LICENSE). Le
logiciel peut être utilisé, modifié et redistribué ; les versions
modifiées distribuées doivent rester sous la même licence, avec leur code
source. llama.cpp est sous licence MIT. Le modèle d'IA n'est pas inclus
(téléchargé au premier lancement) et a sa propre licence.
