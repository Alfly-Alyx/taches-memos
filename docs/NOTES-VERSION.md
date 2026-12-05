# Tâches et mémos — version de test

**Ceci est une version de test.** L'application fonctionne, mais elle est
encore en développement : des fonctions peuvent changer, et il peut rester
des erreurs. Gardez une copie de ce qui est important.

## Fichiers

- `taches-memos-…-windows-installation.exe` : installateur Windows 10/11
  (64 bits), sans droits d'administrateur. **Recommandé.**
- `taches-memos-windows.zip` : la même application, sans installation
  (décompresser puis lancer `taches_memos.exe`).
- `taches-memos-android.apk` : Android 7 ou plus récent (processeur
  64 bits). Android demandera d'autoriser l'installation depuis cette
  source.
- `SHA256SUMS.txt` : empreintes des fichiers.

Windows peut afficher « Windows a protégé votre ordinateur » (fichier non
signé) : « Informations complémentaires » puis « Exécuter quand même ».

## Premier lancement

L'application télécharge le modèle d'IA (Qwen3.5 4B, environ 2,7 Go,
depuis Hugging Face, sans compte). Prévoir une connexion Wi-Fi. Ensuite,
tout fonctionne hors ligne : les textes ne quittent jamais l'appareil.

Configuration conseillée : PC avec 8 Go de mémoire (l'IA en utilise
jusqu'à 4,6 Go pendant un calcul) ; téléphone avec 8 Go.

## Mises à jour

L'application vérifie elle-même les nouvelles versions (au lancement, puis
toutes les 12 heures). Sous Windows, la mise à jour se télécharge seule et
un bandeau propose « Redémarrer et installer ». Sous Android, un bandeau
propose « Mettre à jour », puis Android demande la confirmation.

## Ce qui est prêt

- Tâches et mémos, listes, étapes, liens entre tâches et mémos.
- IA locale : échéance, importance, durée et dépendances proposées ;
  tâches repérées dans un texte ; reformuler, scinder, fusionner.
- Import de texte, de PDF et de Microsoft To Do (copier-coller ou PDF).
- Synchronisation chiffrée par SFTP (serveur personnel) ou Nextcloud, avec
  un pseudo par personne.

## Encore en test

- Google Drive et OneDrive (désactivés sans identifiants d'application).
- Durées de l'IA sur les appareils les plus modestes (environ 20 s pour
  une suggestion sur un PC portable i5 de 2018, environ 1 min sur un
  téléphone).

Signaler un problème : onglet « Issues » du dépôt.
