# Règles de confidentialité — Tâches et mémos

*English below.* Dernière mise à jour : 27 décembre 2026.

L'application ne demande pas de compte, ne contient ni publicité, ni outil
de statistiques ou de suivi. Son auteur ne reçoit aucune donnée.

**Sur l'appareil.** Tâches, mémos, réglages et modèle d'IA sont enregistrés
sur l'appareil. Les identifiants des services connectés sont gardés dans le
stockage sécurisé du système. Un journal technique (durées, mesures de
l'appareil, messages d'erreur) reste sur l'appareil et n'est jamais envoyé.
L'IA calcule sur l'appareil.

**Ce qui peut quitter l'appareil**, vers des services que vous choisissez :

- *Synchronisation avec un stockage* (SFTP, FTPS, WebDAV, Nextcloud, Google
  Drive, OneDrive) : si vous en configurez un, tâches et mémos y sont
  envoyés, chiffrés avant l'envoi.
- *Services de tâches* (CalDAV, Todoist, Vikunja, Microsoft To Do) : si vous
  en connectez un, il reçoit les tâches et peut les lire. Ses propres règles
  de confidentialité s'appliquent.
- *Téléchargement du modèle d'IA* : le fichier vient de Hugging Face, qui
  reçoit l'adresse IP de l'appareil. Aucune tâche n'est envoyée.
- *Recherche de l'IA sur internet*, désactivée par défaut : jusqu'à 4 mots du
  titre d'une tâche sont envoyés à Wikipédia, qui reçoit aussi l'adresse IP.
- *Mises à jour* : la version diffusée sur GitHub interroge GitHub, qui
  reçoit l'adresse IP. La version Google Play ne le fait pas.

**Sauvegarde des réglages.** Si vous la demandez, un fichier est créé à
l'endroit que vous choisissez. Il contient vos réglages, vos comptes de
synchronisation et leurs mots de passe, chiffrés avec votre mot de passe.

**Suppression.** Désinstaller l'application efface ses données de
l'appareil. Les données envoyées à un stockage ou à un service s'effacent
chez lui.

**Contact.** https://github.com/Alfly-Alyx/taches-memos/issues

---

# Privacy policy — Tâches et mémos

Last updated: 27 December 2026.

The app requires no account and contains no advertising, analytics or
tracking. Its author receives no data.

**On the device.** Tasks, notes, settings and the AI model are stored on the
device. Credentials for connected services are kept in the system's secure
storage. A technical log (timings, device measurements, error messages)
stays on the device and is never sent. The AI runs on the device.

**What may leave the device**, to services you choose:

- *Sync with a storage service* (SFTP, FTPS, WebDAV, Nextcloud, Google Drive,
  OneDrive): if you set one up, tasks and notes are sent to it, encrypted
  before sending.
- *Task services* (CalDAV, Todoist, Vikunja, Microsoft To Do): if you connect
  one, it receives the tasks and can read them. Its own privacy policy
  applies.
- *AI model download*: the file comes from Hugging Face, which receives the
  device's IP address. No task is sent.
- *AI web lookup*, off by default: up to 4 words of a task title are sent to
  Wikipedia, which also receives the IP address.
- *Updates*: the version distributed on GitHub queries GitHub, which receives
  the IP address. The Google Play version does not.

**Settings backup.** If you ask for it, a file is created where you choose.
It contains your settings, sync accounts and their passwords, encrypted with
your own password.

**Deletion.** Uninstalling the app erases its data from the device. Data sent
to a storage or task service must be deleted there.

**Contact.** https://github.com/Alfly-Alyx/taches-memos/issues
