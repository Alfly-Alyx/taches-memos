# Version Google Play

Même code que la version diffusée sur GitHub, compilé avec un réglage de
plus :

```
flutter build appbundle --release --dart-define=PLAY_STORE=true
```

Résultat : `build/app/outputs/bundle/release/app-release.aab`. Sans ce
réglage, rien ne change dans la version GitHub.

## Différences

| | GitHub | Google Play |
|---|---|---|
| Rappels à l'heure exacte | `USE_EXACT_ALARM`, d'office | `SCHEDULE_EXACT_ALARM`, accordée par l'utilisateur (Android 14 et plus) ; sans elle, rappels approximatifs |
| Mise à jour | par l'appli, depuis GitHub | par Google Play ; `REQUEST_INSTALL_PACKAGES` retirée |
| Premier téléchargement du modèle d'IA | seul, en Wi-Fi | lancé par l'utilisateur, puis repris seul en Wi-Fi |
| IA, appli quittée | toutes les tâches en attente | seulement les tâches que l'utilisateur vient d'ajouter ; le reste, appli ouverte |
| Notification de l'IA | sans bouton | bouton « Arrêter » |
| Règles de confidentialité | — | lien dans Paramètres |

Les différences sont dans `lib/store/play_store.dart` (et ses usages) et
`android/app/src/play/AndroidManifest.xml`.

## Signature : une clé commune

La version Google Play et les APK diffusés sur GitHub utilisent la même clé
(RSA 4096), qui remplace la clé de débogage des anciens APK. Clé, mots de
passe et lignée restent hors du dépôt, avec une copie de secours : sans la
clé, plus aucune mise à jour des APK GitHub n'est possible.

**1. Créer la clé et la lignée** (une seule fois). La lignée est la preuve,
signée par l'ancienne clé, que la nouvelle lui succède ; garder aussi
l'ancienne clé. Les mots de passe sont demandés à l'écran.

```
keytool -genkeypair -keystore publication.p12 -storetype PKCS12 -alias taches-memos -keyalg RSA -keysize 4096 -validity 10950 -dname "CN=Taches et memos"
apksigner rotate --out lignee.bin --old-signer --ks debug.keystore --ks-key-alias androiddebugkey --new-signer --ks publication.p12 --ks-key-alias taches-memos
```

**2. Version Google Play** : indiquer la clé dans `android/key.properties`
(`storeFile`, `storePassword`, `keyAlias`, `keyPassword`), puis compiler le
`.aab`.

**3. APK GitHub** : le compiler, puis le signer avec les deux clés. Cette
étape est obligatoire : signé avec la nouvelle clé seule, il serait refusé
par-dessus un ancien APK.

```
apksigner sign --rotation-min-sdk-version 28 --lineage lignee.bin --ks debug.keystore --ks-key-alias androiddebugkey --next-signer --ks publication.p12 --ks-key-alias taches-memos --out taches-memos.apk app-release.apk
apksigner verify --verbose --print-certs taches-memos.apk
```

Android 9 et plus passe alors à la nouvelle clé. Android 7 et 8 ne
connaissent pas la lignée et gardent l'ancienne : la mise à jour depuis
GitHub y fonctionne, pas le passage à la version Google Play.

**4. Play Console** : à la création de l'application, fournir cette clé pour
la signature d'application au lieu de laisser Google en créer une (outil
PEPK de la Play Console). Google en garde une copie. À faire avant tout test
ouvert ou mise en production : ensuite, elle ne peut plus être remplacée
librement.

## Passer d'une version à l'autre

Les deux versions ont le même identifiant (`fr.alyx.taches_memos`). Avec la
clé commune, l'une s'installe par-dessus l'autre, réglages et tâches
conservés, si son numéro de build est égal ou supérieur. Depuis un ancien
APK signé avec la clé de débogage, installer d'abord un APK GitHub signé
avec les deux clés.

**À essayer en test interne** : sur Android 17, Google peut ajouter sa propre
clé post-quantique ; le passage de Google Play vers GitHub n'y est pas
garanti.

En secours, si Android refuse l'installation :

1. synchroniser ;
2. Paramètres › « Sauvegarder les réglages », avec un mot de passe ; garder
   le fichier hors de l'application (Téléchargements, par exemple) ;
3. désinstaller, puis installer l'autre version ;
4. Paramètres › « Restaurer les réglages » : apparence, réglages de l'IA,
   comptes et mots de passe reviennent, puis les tâches et mémos par la
   synchronisation.

Le modèle d'IA (2,7 Go) est alors à télécharger de nouveau. Sans
synchronisation, les tâches et mémos sont perdus à la désinstallation.

## Déclarations dans la Play Console

- **Service de premier plan `dataSync`** : téléchargement du modèle d'IA,
  lancé par l'utilisateur avec « Télécharger » ; interrompu, il faudrait
  rouvrir l'appli pour le finir. Vidéo : Paramètres › IA intégrée ›
  Télécharger, puis la notification.
- **Service de premier plan `specialUse`** : calcul de l'IA sur l'appareil, pour une tâche
  que l'utilisateur vient d'ajouter ; sans lui, Android ralentit ou coupe le
  calcul écran éteint. Il s'arrête dès la fin du calcul, ou avec « Arrêter »
  dans la notification. Vidéo : ajout d'une tâche, notification et son
  bouton, résultat.
- **Règles de confidentialité** : adresse de [CONFIDENTIALITE.md](CONFIDENTIALITE.md).
- **Sécurité des données** : à remplir d'après ce même document.
