# Architecture

## Contraintes

- Applications **Windows** et **Android**, interface simple et sans couleurs.
- **IA locale et confidentielle** : aucun compte ni API d'IA en ligne.
- **Serveur** : hébergement OVH Perso, utilisé **uniquement comme espace de
  fichiers en SFTP** (pas de PHP ni de MySQL pour l'application). Il contient
  déjà d'autres sites, qu'il ne faut pas perturber.
- Stockages optionnels, codés en fin de projet : Nextcloud (WebDAV),
  Google Drive et OneDrive (ces deux derniers en statut « test »).
- Logiciel **open source**, publié sur GitHub.

## Choix techniques

| Sujet | Choix | Raison |
|---|---|---|
| Interface | Flutter (Dart) | Un seul code pour Windows et Android ; builds par GitHub Actions. |
| Données locales | SQLite (sqflite / FFI sur Windows) | Fonctionne hors ligne ; fiable ; aucun serveur. |
| Synchronisation | Journaux de modifications chiffrés, déposés en fichiers | Le serveur n'exécute rien : il stocke seulement des fichiers. |
| IA sur PC | llama.cpp, processeur seul, un seul modèle pour tous les appareils : Qwen3.5 4B Q4_K_M (Apache-2.0) | PC cible : Dell Latitude E5490 (Intel « U » 15 W, sans carte graphique dédiée). |
| IA sur Android | Petit modèle (1 à 2 milliards de paramètres) ou règles simples | La mémoire et la batterie limitent la taille du modèle. |

## Modèle de données

Tâches et mémos partagent une même table `items`, distinguée par `kind`
(`task` ou `memo`). « Transformer » consiste à changer `kind` : l'élément
garde son identifiant, son texte et ses liens.

- `lists` : listes.
- `items` : tâches et mémos (titre, texte, échéance, importance, durée
  estimée, terminé…).
- `links` : liens non orientés entre deux éléments (plusieurs-à-plusieurs).
  Les deux identifiants sont stockés triés pour éviter les doublons.
- `suggestions` : suggestion d'IA en attente pour une tâche (identifiant =
  celui de la tâche, contenu en JSON). Synchronisée ; `deleted` une fois
  appliquée, ignorée ou vide, ce qui évite de réanalyser la tâche.
- `deps` : dépendances orientées entre tâches (`task_id` attend
  `depends_on_id`). Les cycles sont refusés à la création.

Chaque enregistrement porte un identifiant **UUID**, une date de modification
`updated_at`, l'appareil auteur `updated_by` et un indicateur `deleted`. Les
suppressions sont logiques pour pouvoir être propagées aux autres appareils.

## « Compte »

Un compte est un **pseudo** et un **espace de données** :

- le pseudo : plusieurs personnes partagent le même serveur, chacune dans
  `personnes/<pseudo>/` (sans mot de passe propre) ;
- un connecteur de stockage et ses paramètres (par exemple, hôte, port,
  utilisateur et clé SFTP, dossier distant) ;
- un identifiant d'espace (UUID) ;
- une clé de chiffrement aléatoire, rangée sur le serveur et verrouillée
  par l'accès au serveur (mot de passe SFTP…) : aucun secret de plus à
  saisir.

Chaque appareil a son propre identifiant (créé au premier lancement).
Ajouter un appareil revient à lui transmettre les paramètres de l'espace,
par exemple par un QR code affiché sur le PC.

## Stockage et synchronisation

### Interface commune

Tous les connecteurs implémentent `StorageBackend`
(`lib/storage/storage_backend.dart`) : `list`, `read`, `write`, `delete` et
`checkConnection`. La synchronisation ne connaît que cette interface. Une
même suite de tests (`test/storage_test.dart`) sert de contrat pour chaque
connecteur.

| Connecteur | Étape | Remarque |
|---|---|---|
| Dossier local | 1 (fait) | Tests automatiques seulement (non proposé dans l'appli : la synchro se fait vers un stockage distant). |
| SFTP | 2 (fait) | Connecteur principal (hébergement OVH). |
| Nextcloud / WebDAV | 6 (fait) | `webdav_backend.dart` : PROPFIND (profondeur 1), PUT dans un `.tmp` puis MOVE, MKCOL. Testé sur un vrai serveur WebDAV (wsgidav, en CI aussi). |
| Google Drive | 6 (fait, « test ») | `google_drive_backend.dart`, API Drive v3, droit `drive.file`. Les chemins sont résolus par nom puis mis en cache. Testé sur un simulateur. |
| OneDrive | 6 (fait, « test ») | `onedrive_backend.dart`, Microsoft Graph, dossier d'application (`special/approot`, droit `Files.ReadWrite.AppFolder`). Testé sur un simulateur. |

Connexion Google / Microsoft (`oauth.dart`) : OAuth 2.0 pour application
installée, avec PKCE et une redirection vers un port local
`http://127.0.0.1:<port>/`. Le jeton durable est gardé dans le stockage
sécurisé et remplacé quand le fournisseur en donne un nouveau (rotation).
Un refus 401 provoque un renouvellement du jeton d'accès puis un nouvel
essai, et un 429 ou un 503 une attente (`Retry-After`). Les identifiants
d'application sont fournis à la compilation (`--dart-define`), jamais dans
le dépôt.

Limites connues :

- Les simulateurs suivent la documentation des API. Le comportement réel
  de Google et de Microsoft n'a pas été vérifié, faute de compte et
  d'identifiant d'application.
- Sur Android, la redirection vers un port local suppose que l'application
  reste active pendant la connexion dans le navigateur. Si ce n'est pas le
  cas, il faudra une redirection par schéma d'application.

### Principe (étape 2, fait)

Sans programme côté serveur, deux appareils ne doivent jamais écrire le même
fichier. Chaque appareil écrit donc **ses propres fichiers** :

```
<dossier>/personnes/<pseudo>/
  espace.json                 identifiant, version du format (2), paramètres
                              Argon2id, clé de l'espace chiffrée par la clé
                              dérivée de l'accès au serveur
  journaux/<appareil>/<n>.bin modifications de cet appareil, numérotées
                              sur 10 chiffres, jamais réécrites
```

Plus tard : `instantanes/<appareil>.bin`, un état complet périodique pour
accélérer l'arrivée d'un nouvel appareil et permettre de supprimer les
vieux journaux.

1. Chaque modification locale marque l'enregistrement « à envoyer »
   (colonne `dirty`).
2. À la synchronisation, l'appareil lit d'abord les fichiers des autres
   appareils qu'il n'a pas encore vus, puis envoie un nouveau fichier de
   journal avec ses enregistrements « à envoyer ».
3. La fusion se fait enregistrement par enregistrement : la version dont
   `updated_at` est la plus récente l'emporte (à égalité, l'identifiant
   d'appareil départage). Pour les tâches et mémos (0.3), elle se fait
   **champ par champ** : chaque élément garde l'heure de dernière
   modification de chaque champ (`field_times`), et chaque champ prend sa
   version la plus récente. Les suppressions sont des modifications comme
   les autres. Un fichier de journal illisible est signalé, noté
   (`sync_failed:<appareil>`) et réessayé, sans bloquer les autres.
   La colonne `reminders` (rappels d'échéance, schéma 8) n'est envoyée que
   pour une tâche qui a eu un rappel, pour ne pas bloquer un appareil resté
   en 0.3.9.
4. Tous les fichiers sont **chiffrés sur l'appareil** (AES-256-GCM, clé
   aléatoire de l'espace). Cette clé est verrouillée dans `espace.json` par
   une clé dérivée de l'accès au serveur (Argon2id : 19 Mio, 2 passes) ;
   après un changement de mot de passe, un appareil qui la connaît la
   reverrouille (`openOrCreateSpace`, `knownKey`). Le chemin
   du fichier est authentifié : un fichier déplacé ou modifié est rejeté.
   L'hébergeur ne voit que des octets illisibles.
5. Un numéro de journal déjà publié n'est jamais réutilisé, même si le
   compteur local est perdu : l'appareil repart du plus grand numéro trouvé
   sur le serveur.

Code : `lib/sync/` (`crypto.dart`, `space.dart`, `sync_engine.dart`,
`sync_controller.dart`) et `lib/storage/sftp_backend.dart`.

Limites connues :

- Listes, liens, dépendances et suggestions se fusionnent par
  enregistrement entier. Le même champ modifié sur deux appareils hors
  ligne garde la version la plus récente. La fusion repose sur l'horloge
  des appareils.
  Une modification est toujours datée au moins 1 ms après la version
  connue de l'enregistrement, pour qu'une horloge en retard ne la fasse
  pas perdre. Une écriture locale ne touche que les champs modifiés,
  relus en base dans la même transaction.
- Les étapes d'une tâche forment un seul champ : deux appareils qui
  modifient des étapes différentes hors ligne gardent la liste la plus
  récente.
- Une suppression l'emporte sur une modification d'un autre champ faite
  ailleurs : l'élément reste supprimé (« Annuler » le fait revenir avec
  la modification).
- Les éléments enregistrés avant la 0.3 n'ont pas d'heure par champ
  (comptée 0) : à la première fusion, la version la plus récente de
  l'élément entier l'emporte. Synchroniser, puis mettre tous les appareils
  en 0.3 avant de modifier.
- Un nouvel appareil relit tous les journaux depuis le début (pas encore
  d'instantanés).
- Pas encore d'ajout d'appareil par QR code : les réglages se saisissent à
  la main.
- Sur Android, la sauvegarde automatique de l'application est désactivée,
  pour que les secrets ne quittent pas le téléphone.

### Plusieurs supports (fait)

Le stockage principal ne change pas : ses journaux chiffrés portent toutes les
données vers tous les appareils. `SupportManager` (`lib/sync/supports.dart`)
ajoute d'autres supports :

- un **service de tâches** (`TaskService`, `lib/services/`), qui échange les
  tâches elles-mêmes. `ServiceSync` fusionne champ par champ à partir du
  dernier état commun (table locale `remote_state`) ;
- un **second stockage de fichiers** : un autre `SyncEngine`, avec son propre
  espace et sa propre mémoire de ce qui est envoyé (`sent_rows`).

Cycle : réservation des tâches à créer, stockage principal, chaque support
(l'échec de l'un n'arrête pas les autres), puis de nouveau le stockage
principal s'il reste quelque chose à envoyer.

La table synchronisée `refs` dit où est chaque tâche (`claim`, `live`,
`gone`). Un appareil **réserve** la création (`claim`) avant de la faire :
deux appareils ne créent pas deux fois la même tâche. La réservation la plus
ancienne gagne et expire après 24 h.

- **Combiné** : une tâche reste dans les supports où elle a une référence.
- **Cloné**, ou un seul support : chaque tâche en cours va partout.
- Un support resté seul après une déconnexion en mode combiné ne reçoit pas
  les tâches des autres sans accord.
- Suppressions en nombre (plus de 10, et plus qu'il n'en reste) : gardées
  jusqu'à confirmation.

Essais : `test/service_contract.dart` est passé par chaque connecteur ;
`test/services_real_test.dart` l'exécute contre un vrai serveur CalDAV et un
vrai Vikunja si `CALDAV_TEST_*` et `VIKUNJA_TEST_*` sont définis. Todoist et
Microsoft To Do ne sont essayés que sur simulateur. Limites : l'API v1 de
Vikunja est appelée à disparaître dans sa version 4 ; Todoist ne donne pas les
étapes terminées à un appareil qui se connecte.

Sur l'hébergement OVH, le dossier doit être **hors du dossier web public**
(`www`), afin que les fichiers ne soient pas accessibles depuis Internet.

## IA intégrée (étape 4, refaite le 2026-12-04)

Exigence : l'IA fait partie de l'application, sans logiciel externe
(ni `llama-server`, ni Ollama).

- **Moteur natif** (`packages/llama_embarque`) : extension Flutter FFI.
  `src/llama_embarque.cpp` est une fine couche C au-dessus de llama.cpp
  (charger un `.gguf`, générer une réponse au format de conversation du
  modèle, contrainte par une grammaire GBNF, mesures, annulation, libérer).
  `src/CMakeLists.txt` récupère llama.cpp à la version `b12889` pendant la
  compilation et le lie en statique : `llama_embarque.dll` (Windows),
  `libllama_embarque.so` (Android arm64 et x86-64, Linux). Processeur seul ;
  sur x86-64, AVX2 + FMA + F16C sans optimisation propre à la machine qui
  compile (la bibliothèque doit tourner sur le Latitude).
- **`EmbeddedEngine`** (`lib/ai/embedded_engine.dart`) : charge le modèle
  dans un isolate dédié (l'interface ne se fige jamais), une demande à la
  fois, un fil par cœur physique (4 au plus sur téléphone), contexte 4096.
  `unload()` interrompt une génération en cours et libère la mémoire.
- **Grammaire** (`lib/ai/gbnf.dart`) : conversion du schéma JSON de chaque
  demande en GBNF ; la sortie est toujours un JSON lisible.
- **Modèle** (`lib/ai/model_manager.dart`) : *Qwen3.5 4B* `Q4_K_M` (dépôt
  `unsloth/Qwen3.5-4B-GGUF`, réflexion désactivée par un bloc `<think>` vide),
  téléchargé par l'application **au premier lancement** depuis Hugging
  Face (API publique, sans compte) dans `<données de l'appli>/ia/`.
  Fichier `.part` repris après coupure (en-tête `Range`), empreinte
  SHA-256 comparée à celle publiée, puis renommé. Barre de progression en
  haut de la liste ; l'IA s'active d'elle-même une fois le modèle prêt
  (sauf si l'utilisateur l'a désactivée).
- **Assistant** (`lib/ai/assistant.dart`) : demandes en JSON contraint,
  longueurs et nombres d'éléments bornés. Chaque réponse est validée
  (dates à ±2 ans, dépendances existantes, 2 à 6 étapes). Les indices
  explicites du titre (« demain », « urgent », « 30 min ») l'emportent sur
  le modèle ; en cas d'échec, repli sur les règles.
- **Contrôleur** (`lib/ai/ai_controller.dart`) : réglages stockés dans la
  base (non synchronisés : chaque appareil a son modèle), demandes à la
  demande, file de suggestions de fond soumise à la politique d'énergie,
  déchargement après inactivité, `benchmark()` pour « Tester l'IA ».
- **Interface** : carte « Suggestions de l'IA » dans le détail d'une tâche,
  actions Reformuler / Scinder / Fusionner, « Analyser avec l'IA » à
  l'import, Paramètres › IA intégrée. Les actions à la demande sont
  **présentées pour validation** ; l'analyse de fond remplit elle-même
  les champs vides (échéance, importance, durée) et pose les dépendances.
- **Règles** : le score de priorité (`lib/state/priority.dart`) reste
  actif sans modèle ; les tâches bloquées par une dépendance passent après.
- **Délégation par la synchronisation** : un appareil qui a l'IA analyse
  les tâches créées depuis sa mise en service (méta `ai_since`), y compris
  celles reçues d'autres appareils, et enregistre la suggestion dans la
  table `suggestions`. Les autres appareils l'affichent après
  synchronisation.
- **Tests** : moteur factice pour la logique ; test réel du moteur intégré
  avec `LLAMA_EMBARQUE_LIB` et `LLAMA_TEST_MODEL` ; faux Hugging Face local
  pour le téléchargement (reprise, empreinte, absence de réseau) ;
  mesures sans interface dans `test_mesures/mesure_ia_test.dart`.

## Import (étape 3, fait)

- **Texte libre / copier-coller depuis Microsoft To Do** : analyse par
  règles (`lib/import/text_import.dart`, `french_dates.dart`) : puces et
  cases, titres de section → listes, métadonnées To Do (« Échéance : … »,
  « Importante »), dates en français, importance, durée. Les paragraphes
  sans action deviennent des mémos. L'IA (étape 4) pourra affiner.
- **PDF** : extraction du texte sur l'appareil avec PDFium (`pdfrx`), puis
  même analyse. Les PDF scannés (sans texte) ne sont pas encore lus.
- **Exports d'autres logiciels** (`lib/import/other_apps.dart`) : Todoist,
  TickTick, Asana, Google Tasks, Trello, Tasks.org, Vikunja. Écrits d'après
  la documentation ou le code public de chacun, pas d'après de vrais exports.
- Aperçu modifiable avant l'ajout ; listes existantes réutilisées (même
  nom, sans tenir compte des majuscules).

## Énergie

Exigence : économiser batterie et ressources sans empêcher l'IA de
travailler. Les règles sont dans `lib/energy/energy_policy.dart` (testées) ;
`energy_monitor.dart` suit le premier plan, le secteur, le niveau de
batterie et le mode économie (`battery_plus`).

| Activité | Règle |
|---|---|
| Synchro périodique | Premier plan seulement ; 5 → 10 → 20 → 30 min tant que rien ne change ; 10 → 60 min sur batterie faible. |
| Synchro après modification | 10 s (60 s sur batterie faible). |
| Passage en arrière-plan | Envoi des modifications restantes, puis arrêt. |
| IA à la demande | Toujours autorisée. |
| IA de fond | En charge, ou au premier plan avec ≥ 40 % et hors mode économie. |
| Modèle d'IA en mémoire | Déchargé après 2 min d'inactivité (15 min sur secteur). |

L'IA elle-même n'est pas utilisée pour économiser l'énergie : c'est le
principal consommateur. L'« apprentissage » se limite à l'intervalle de
synchronisation qui s'adapte à l'activité réelle.

## Rappels d'échéance

Flutter calcule les prochains rappels (`lib/reminders/`) et les confie au
système par le canal `fr.alyx.taches_memos/rappels` :

- Android : `Rappels.kt`, une alarme à la fois.
- Windows : `windows/runner/rappels.cpp`, une tâche du Planificateur à la
  fois. Elle lance `taches_memos.exe --rappels`, sans fenêtre, et rattrape
  une heure manquée. La désinstallation appelle `--retirer-rappels`. Un clic
  ouvre `taches-memos:tache/<id>`, transmis à la fenêtre déjà ouverte
  (`instance_unique.cpp`).

## Feuille de route

1. **Base** (fait) : tâches, mémos, listes, liens, onglets sur téléphone,
   colonnes sur PC, Transformer / Créer lié, interface de stockage commune,
   builds Windows et Android.
2. **Synchronisation SFTP chiffrée** (fait) : écran « Compte », journaux,
   fusion, chiffrement. Reste à faire : QR code d'ajout d'appareil,
   instantanés.
3. **Import** (fait) : texte collé, copie To Do, PDF ; détection par
   règles. Économie d'énergie (fait).
4. **IA intégrée** (fait) : suggestions (échéance, importance, durée,
   dépendances), détection de tâches, reformuler / fusionner / scinder,
   dépendances entre tâches. llama.cpp compilé dans l'appli, modèle
   téléchargé au premier lancement.
5. **IA sur Android** (fait) : même moteur intégré sur le téléphone, et
   suggestions d'un autre appareil reçues par la synchronisation.
6. **Connecteurs supplémentaires** (fait) : Nextcloud, Google Drive et
   OneDrive (« test »).

7. **Services de tâches et modes combiné ou cloné** (fait) : CalDAV et
   Vikunja, Todoist et Microsoft To Do (« test »).

À venir : mesures sur le PC et les téléphones pour affiner les réglages,
installateur Windows, QR code d'ajout d'appareil, instantanés, dépôt
public.
