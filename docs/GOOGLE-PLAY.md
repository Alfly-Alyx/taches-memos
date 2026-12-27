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
| Règles de confidentialité | — | lien dans Paramètres |

Les différences sont dans `lib/store/play_store.dart` (et ses usages) et
`android/app/src/play/AndroidManifest.xml`.

## Signature

Google Play refuse la clé de débogage. Créer une clé d'envoi (RSA, 2048 bits
au moins), jamais dans le dépôt, et l'indiquer dans `android/key.properties`
(`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) le temps de cette
compilation. Laisser ce fichier en place changerait aussi la signature des
APK diffusés sur GitHub, qu'Android refuserait alors comme mise à jour.

Une appli signée autrement ne remplace pas celle déjà installée sous le même
identifiant (`fr.alyx.taches_memos`) : il faut désinstaller la version
GitHub, donc synchroniser d'abord.

## Déclarations dans la Play Console

- **Service de premier plan `dataSync`** : téléchargement du modèle d'IA,
  lancé par l'utilisateur avec « Télécharger » ; interrompu, il faudrait
  rouvrir l'appli pour le finir. Vidéo : Paramètres › IA intégrée ›
  Télécharger, puis la notification.
- **Service de premier plan `specialUse`** : calcul de l'IA sur l'appareil
  après l'ajout d'une tâche ; sans lui, Android ralentit ou coupe le calcul
  écran éteint. Vidéo : ajout d'une tâche, notification, résultat.
- **Règles de confidentialité** : adresse de [CONFIDENTIALITE.md](CONFIDENTIALITE.md).
- **Sécurité des données** : à remplir d'après ce même document.
