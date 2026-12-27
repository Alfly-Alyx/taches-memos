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

## Signature

Google Play refuse la clé de débogage. Créer une clé d'envoi (RSA, 2048 bits
au moins), jamais dans le dépôt, et l'indiquer dans `android/key.properties`
(`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) le temps de cette
compilation. Laisser ce fichier en place changerait aussi la signature des
APK diffusés sur GitHub, qu'Android refuserait alors comme mise à jour.

## Passer d'une version à l'autre

Les deux versions ont le même identifiant (`fr.alyx.taches_memos`) mais pas
la même signature : Android oblige à désinstaller l'une avant d'installer
l'autre. La clé actuelle des APK GitHub est une clé de débogage, que Google
Play n'accepte pas, et Google signe les nouvelles applis avec ses propres
clés (dont une clé post-quantique vérifiée par Android 17).

Dans un sens comme dans l'autre :

1. synchroniser ;
2. Paramètres › « Sauvegarder les réglages », avec un mot de passe ; garder
   le fichier hors de l'application (Téléchargements, par exemple) ;
3. désinstaller, puis installer l'autre version ;
4. Paramètres › « Restaurer les réglages » : apparence, réglages de l'IA,
   comptes et mots de passe reviennent, puis les tâches et mémos par la
   synchronisation.

Le modèle d'IA (2,7 Go) est à télécharger de nouveau. Sans synchronisation,
les tâches et mémos sont perdus à la désinstallation.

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
