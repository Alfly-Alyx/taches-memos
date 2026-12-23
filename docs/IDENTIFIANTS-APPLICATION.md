# Identifiants d'application Microsoft et Google

Google Drive, OneDrive et Microsoft To Do demandent un **identifiant
d'application**, à créer une seule fois. Il ne donne accès à aucune donnée :
chaque utilisateur se connecte ensuite avec son propre compte. Ces
identifiants ne sont jamais écrits dans le dépôt. Deux façons de les fournir :

- **dans l'appli** : Compte et synchronisation › Google Drive, OneDrive ou
  Microsoft To Do, champ « Identifiant d'application (client) » ; à refaire
  sur chaque appareil ;
- **à la compilation** (partie 3) : l'appli compilée le contient déjà.

## 1. Microsoft (OneDrive et Microsoft To Do)

1. Ouvrir <https://entra.microsoft.com> et se connecter avec le compte
   Microsoft. Depuis 2024, Microsoft demande un « annuaire » (tenant) pour
   créer une application : avec un compte personnel, il peut être nécessaire
   de créer d'abord un compte Azure gratuit (<https://azure.microsoft.com/free>).
2. **Applications › Inscriptions d'applications › Nouvelle inscription**.
   - Nom : `Tâches et mémos`.
   - Types de comptes : **Comptes dans un annuaire organisationnel et comptes
     Microsoft personnels**.
   - URI de redirection : plateforme **Client public/natif (mobile et
     bureau)**, valeur `http://localhost`.
3. Dans **Manifeste**, ajouter aussi l'adresse `http://127.0.0.1` (l'appli
   reçoit la réponse sur 127.0.0.1, port choisi à chaque connexion ; Microsoft
   ignore le port pour cette adresse) dans `replyUrlsWithType`, type
   `InstalledClient`. Enregistrer.
4. **Authentification** : « Autoriser les flux clients publics » = **Oui**.
5. **Autorisations d'API › Ajouter › Microsoft Graph › Autorisations
   déléguées** : `Files.ReadWrite.AppFolder`, `Tasks.ReadWrite`,
   `Tasks.Read`, `offline_access`.
6. Copier l'**ID d'application (client)** (page Vue d'ensemble).

## 2. Google (Google Drive)

1. Ouvrir <https://console.cloud.google.com>, créer un projet
   `Taches et memos`.
2. **API et services › Bibliothèque** : activer **Google Drive API**.
3. **Écran de consentement OAuth** (Google Auth Platform) : type
   **Externe**, nom `Tâches et mémos`, adresse de contact ; champ d'accès
   `.../auth/drive.file` (fichiers créés par l'appli seulement) ; puis
   **Publier l'application** (sinon seuls les « utilisateurs test » peuvent
   se connecter, et la connexion expire après 7 jours).
4. **Identifiants › Créer des identifiants › ID client OAuth**, type
   **Application de bureau**.
5. Copier l'**ID client** et le **code secret du client** (Google le
   demande pour les applications de bureau sans le considérer comme secret).

## 3. À la compilation (facultatif)

Dans <https://github.com/Alfly-Alyx/taches-memos/settings/secrets/actions>,
**New repository secret** pour chacun :

| Nom | Valeur |
|---|---|
| `ONEDRIVE_CLIENT_ID` | ID d'application Microsoft |
| `GOOGLE_CLIENT_ID` | ID client Google |
| `GOOGLE_CLIENT_SECRET` | code secret du client Google |

La compilation des versions (`.github/workflows/build.yml`) les transmet à
l'appli. Sans eux, l'appli demande l'identifiant à la connexion.

---

# Microsoft and Google app IDs (English)

Google Drive, OneDrive and Microsoft To Do need an **app ID**, created once.
It gives no access to any data: each user then signs in with their own
account. The IDs are never stored in the repository. Enter them in the app
(Account and sync, on each device), or pass them at build time through GitHub
secrets.

1. **Microsoft** (<https://entra.microsoft.com>): new app registration,
   accounts in any organizational directory and personal Microsoft accounts,
   public client redirect URI `http://localhost`, add `http://127.0.0.1`
   (type `InstalledClient`) in the manifest, allow public client flows,
   delegated Microsoft Graph permissions `Files.ReadWrite.AppFolder`,
   `Tasks.ReadWrite`, `Tasks.Read`, `offline_access`. Copy the Application (client) ID.
   A personal account may first need a free Azure account to get a directory.
2. **Google** (<https://console.cloud.google.com>): new project, enable the
   Google Drive API, external OAuth consent screen with the `drive.file`
   scope, publish it, create an OAuth client ID of type *Desktop app*. Copy
   the client ID and client secret.
3. **GitHub secrets** (optional, build time): `ONEDRIVE_CLIENT_ID`, `GOOGLE_CLIENT_ID`,
   `GOOGLE_CLIENT_SECRET`.
