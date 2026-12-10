# Identifiant d'application Microsoft

OneDrive et l'import par compte Microsoft To Do demandent un **identifiant
d'application**, créé une seule fois par le mainteneur. Il ne donne accès à
aucune donnée : chaque utilisateur se connecte ensuite avec son propre compte.
Cet identifiant n'est jamais écrit dans le dépôt ; il est fourni à la
compilation par un secret GitHub. Sans lui, To Do s'importe par « Imprimer la
liste » en PDF ou par copier-coller. (Google Drive n'est plus proposé.)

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
   déléguées** : `Files.ReadWrite.AppFolder`, `Tasks.Read`, `offline_access`.
6. Copier l'**ID d'application (client)** (page Vue d'ensemble).

## 2. Secret GitHub

Dans <https://github.com/Alfly-Alyx/taches-memos/settings/secrets/actions>,
**New repository secret** :

| Nom | Valeur |
|---|---|
| `ONEDRIVE_CLIENT_ID` | ID d'application Microsoft |

La compilation des versions (`.github/workflows/build.yml`) le transmet à
l'appli. Sans lui, OneDrive et la connexion au compte Microsoft restent
grisés.

---

# Microsoft app ID (English)

OneDrive and the Microsoft To Do account import need an **app ID**,
created once by the maintainer. It gives no access to any data: each user
then signs in with their own account. The ID is never stored in the
repository; it is passed at build time through a GitHub secret. Without it,
To Do can be imported with "Print list" to PDF or by copy-paste. (Google
Drive is no longer offered.)

1. **Microsoft** (<https://entra.microsoft.com>): new app registration,
   accounts in any organizational directory and personal Microsoft accounts,
   public client redirect URI `http://localhost`, add `http://127.0.0.1`
   (type `InstalledClient`) in the manifest, allow public client flows,
   delegated Microsoft Graph permissions `Files.ReadWrite.AppFolder`,
   `Tasks.Read`, `offline_access`. Copy the Application (client) ID.
   A personal account may first need a free Azure account to get a directory.
2. **GitHub secret**: `ONEDRIVE_CLIENT_ID`.
