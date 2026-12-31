# Tâches et mémos pour Linux mobile

*[English below](#tasks-and-memos-for-mobile-linux)*

Version légère de l'appli pour les téléphones Linux (Librem 5, PinePhone…),
sans IA. Écrite en C++ avec Qt et QML, à part de l'appli Android et Windows,
elle lit et écrit le même espace de synchronisation chiffré.

**Comprend :** tâches, mémos, étapes, listes, échéance, importance, durée,
liens, tâches en attente d'une autre, vue Planifié, filtre par mot-clé,
annulation d'une suppression, sélection multiple par appui long, synchronisation SFTP, Nextcloud et WebDAV,
thème clair ou sombre, français et anglais.

**Ne comprend pas encore :** les rappels (ceux des autres appareils sont
conservés, mais ne sonnent pas ici), l'import de fichiers, la sauvegarde des
réglages, la couleur d'accent, FTPS, Google Drive, OneDrive, les autres services de tâches et les
certificats auto-signés.

## Installer

| Système | Paquet |
|---|---|
| PureOS Crimson et Dawn, Mobian, Debian 12 et suivants | `sudo apt install ./taches-memos-mobile_0.2.1-1_arm64.deb` |
| Fedora | `sudo dnf install ./taches-memos-mobile-0.2.1-1.aarch64.rpm` |
| openSUSE | `sudo zypper install --allow-unsigned-rpm ./taches-memos-mobile-0.2.1-1.aarch64.rpm` |

Puis Menu › Paramètres › Connecter un compte, avec les mêmes réglages que sur
Android ou Windows, pseudo compris. Le mot de passe est gardé dans le
trousseau du système. Les données sont dans `~/.local/share/taches-memos`.

## Compiler

Paquets ARM64, avec Docker : `paquets/compiler.sh`.

Sur le téléphone ou un PC, il faut Qt 6.2 ou plus récent, libssh2, OpenSSL 3,
libargon2, libsecret et wayland-client :

```
cmake -S . -B build && cmake --build build && build/essais
```

L'échange avec l'appli Android et Windows se vérifie avec
`test/linux_mobile_echange_test.dart`, à la racine du dépôt.

Licence GPL-3.0. Icônes : [Material Icons](https://github.com/google/material-design-icons),
Google, licence Apache 2.0.

---

# Tasks and memos for mobile Linux

Lightweight version of the app for Linux phones (Librem 5, PinePhone…),
without AI. Written in C++ with Qt and QML, separate from the Android and
Windows app, it reads and writes the same encrypted sync space.

**Included:** tasks, memos, steps, lists, due date, importance, duration,
links, tasks waiting for another one, Planned view, keyword filter, undo after
deleting, multiple selection by long press, SFTP, Nextcloud and WebDAV sync, light or dark theme, English and
French.

**Not included yet:** reminders (those set on other devices are kept, but do
not ring here), file import, settings backup, accent colour, FTPS, Google Drive, OneDrive,
other task services and self-signed certificates.

## Install

| System | Package |
|---|---|
| PureOS Crimson and Dawn, Mobian, Debian 12 and later | `sudo apt install ./taches-memos-mobile_0.2.1-1_arm64.deb` |
| Fedora | `sudo dnf install ./taches-memos-mobile-0.2.1-1.aarch64.rpm` |
| openSUSE | `sudo zypper install --allow-unsigned-rpm ./taches-memos-mobile-0.2.1-1.aarch64.rpm` |

Then Menu › Settings › Connect an account, with the same settings as on
Android or Windows, including the nickname. The password is kept in the system
keyring. Data is stored in `~/.local/share/taches-memos`.

## Build

ARM64 packages, with Docker: `paquets/compiler.sh`.

On the phone or a PC, you need Qt 6.2 or later, libssh2, OpenSSL 3, libargon2,
libsecret and wayland-client:

```
cmake -S . -B build && cmake --build build && build/essais
```

GPL-3.0 licence. Icons: [Material Icons](https://github.com/google/material-design-icons),
Google, Apache 2.0 licence.
