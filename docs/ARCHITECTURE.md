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
| IA sur PC | llama.cpp avec un modèle de 3 à 8 milliards de paramètres (quantifié) | Fonctionne hors ligne sur un PC récent. |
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

Chaque enregistrement porte un identifiant **UUID**, une date de modification
`updated_at`, l'appareil auteur `updated_by` et un indicateur `deleted`. Les
suppressions sont logiques pour pouvoir être propagées aux autres appareils.

## « Compte »

Un compte n'est pas un nom d'utilisateur. C'est un **espace de données** :

- un connecteur de stockage et ses paramètres (par exemple, hôte, port,
  utilisateur et clé SFTP, dossier distant) ;
- un identifiant d'espace (UUID) ;
- une clé de chiffrement dérivée d'une phrase secrète.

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
| Dossier local | 1 (fait) | Tests ; variante PC avec un dossier déjà synchronisé. |
| SFTP | 2 | Connecteur principal (hébergement OVH). |
| Nextcloud / WebDAV | fin | Adresse + mot de passe d'application. |
| Google Drive | fin, « test » | Dossier propre à l'appli ; en mode test, reconnexion tous les 7 jours. |
| OneDrive | fin, « test » | Enregistrement d'application Microsoft. |

### Principe (étape 2)

Sans programme côté serveur, deux appareils ne doivent jamais écrire le même
fichier. Chaque appareil écrit donc **ses propres fichiers** :

```
<dossier de l'espace>/
  espace.json                 identifiant, version du format, sel de la clé
  journaux/<appareil>/<n>.bin modifications de cet appareil, numérotées
  instantanes/<appareil>.bin  état complet périodique (accélère l'arrivée
                              d'un nouvel appareil, permet le ménage)
```

1. Chaque modification locale est ajoutée à un journal en attente.
2. À la synchronisation, l'appareil envoie un nouveau fichier de journal,
   puis lit les fichiers des autres appareils qu'il n'a pas encore vus.
3. La fusion se fait enregistrement par enregistrement : la version dont
   `updated_at` est la plus récente l'emporte (à égalité, l'identifiant
   d'appareil départage). Les suppressions sont des modifications comme les
   autres.
4. Tous les fichiers sont **chiffrés sur l'appareil** (AES-GCM, clé dérivée
   de la phrase secrète par Argon2id). L'hébergeur ne voit que des octets
   illisibles.

Sur l'hébergement OVH, le dossier doit être **hors du dossier web public**
(`www`), afin que les fichiers ne soient pas accessibles depuis Internet.

## IA locale (étapes 3 et suivantes)

- **Règles d'abord** : un score de priorité simple existe déjà
  (`lib/state/priority.dart`). Il reste le repli quand aucun modèle n'est
  installé.
- **PC** : llama.cpp avec un modèle téléchargé à part (non inclus dans le
  dépôt, licence propre). Il propose l'échéance, l'importance, la durée et
  les dépendances, détecte des tâches dans un texte, reformule, fusionne et
  scinde.
- **Android** : petit modèle local ou règles. Les demandes lourdes peuvent
  être mises en file et traitées par le PC à la synchronisation suivante.
- Les propositions de l'IA sont toujours **présentées pour validation**,
  jamais appliquées sans accord.

## Import

- **Texte libre / copier-coller depuis Microsoft To Do** : détection des
  lignes de tâches (puces, cases, dates), puis propositions de l'IA.
- **PDF** : extraction du texte sur l'appareil, puis même traitement.

## Feuille de route

1. **Base** (fait) : tâches, mémos, listes, liens, onglets sur téléphone,
   colonnes sur PC, Transformer / Créer lié, interface de stockage commune,
   builds Windows et Android.
2. **Synchronisation SFTP chiffrée** : écran « Compte », journaux, fusion,
   chiffrement, QR code d'ajout d'appareil.
3. **Import** : texte collé, export To Do, PDF ; détection de tâches par
   règles.
4. **IA locale sur PC** : suggestions (échéance, importance, durée,
   dépendances), détection de tâches, reformuler / fusionner / scinder.
5. **IA sur Android** : petit modèle ou délégation au PC.
6. **Connecteurs supplémentaires** : Nextcloud, Google Drive et OneDrive
   (« test »).
