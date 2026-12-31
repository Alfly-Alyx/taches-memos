#!/bin/sh
# Compile et fabrique les paquets, dans un conteneur ubuntu:22.04.
# Lancé par compiler.sh : /source (lecture seule), /sortie, /compilation.
set -e
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
if [ ! -f /etapes-faites ]; then
  apt-get update -q
  apt-get install -qy --no-install-recommends g++ cmake ninja-build pkg-config rpm file \
    qt6-base-dev qt6-declarative-dev libqt6opengl6-dev libgl-dev libssh2-1-dev libssl-dev \
    libargon2-dev libsecret-1-dev libwayland-dev libwayland-bin libqt6sql6-sqlite
  touch /etapes-faites
fi

cmake -S /source -B /compilation -G Ninja -DCMAKE_BUILD_TYPE=MinSizeRel \
  -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_EXE_LINKER_FLAGS="-Wl,--as-needed -Wl,--gc-sections" \
  -DCMAKE_CXX_FLAGS="-ffunction-sections -fdata-sections -fstack-protector-strong -D_FORTIFY_SOURCE=2"
cmake --build /compilation
QT_QPA_PLATFORM=offscreen /compilation/essais

VERSION=$(sed -n 's/^project(.* VERSION \([0-9.]*\).*/\1/p' /source/CMakeLists.txt)
NOM=taches-memos-mobile
R=/tmp/racine
rm -rf $R; mkdir -p $R
DESTDIR=$R cmake --install /compilation --strip
install -d $R/usr/share/doc/$NOM
install -m644 /source/paquets/copyright $R/usr/share/doc/$NOM/copyright
chmod -R go=rX,u=rwX $R

# ---------------------------------------------------------------- .deb
# Les noms des bibliothèques changent entre Debian 12 (PureOS Crimson) et
# Debian 13 (PureOS Dawn, suffixe « t64 ») : les deux sont acceptés.
ARCH=$(dpkg --print-architecture)
D=/tmp/deb; rm -rf $D; cp -a $R $D; mkdir $D/DEBIAN
cat > $D/DEBIAN/control <<FIN
Package: $NOM
Version: $VERSION-1
Architecture: $ARCH
Maintainer: Alfly-Alyx <175247362+Alfly-Alyx@users.noreply.github.com>
Section: utils
Priority: optional
Homepage: https://github.com/Alfly-Alyx/taches-memos
Installed-Size: $(du -sk $R | cut -f1)
Depends: libc6 (>= 2.35), libstdc++6 (>= 12), libqt6core6t64 (>= 6.2) | libqt6core6 (>= 6.2), libqt6gui6t64 | libqt6gui6, libqt6network6t64 | libqt6network6, libqt6dbus6t64 | libqt6dbus6, libqt6sql6t64 | libqt6sql6, libqt6sql6-sqlite, libqt6qml6, libqt6quick6, libqt6quickcontrols2-6, qml6-module-qtquick, qml6-module-qtquick-controls, qml6-module-qtquick-templates, qml6-module-qtquick-window, qml6-module-qtqml-workerscript, qt6-wayland, libssh2-1t64 | libssh2-1, libssl3t64 | libssl3, libargon2-1, libsecret-1-0, libwayland-client0
Recommends: gnome-keyring | org.freedesktop.secrets, ca-certificates
Description: tasks and memos for Linux phones
 Lists, steps, due dates, importance and links between tasks and memos.
 Data is encrypted before it is sent to your own SFTP, WebDAV or Nextcloud
 server, and shared with the Android and Windows app "Taches et memos".
FIN
dpkg-deb --root-owner-group -Zxz --build $D /sortie/${NOM}_${VERSION}-1_$ARCH.deb

# ---------------------------------------------------------------- .rpm
# Un seul paquet pour Fedora et openSUSE : les bibliothèques sont demandées
# par leur nom de fichier, et les modules QML par l'un ou l'autre nom.
RA=$(uname -m)
cat > /tmp/$NOM.spec <<FIN
Name: $NOM
Version: $VERSION
Release: 1
Summary: Tasks and memos for Linux phones
Summary(fr): Tâches et mémos pour téléphones Linux
License: GPL-3.0-only AND Apache-2.0
URL: https://github.com/Alfly-Alyx/taches-memos
Requires: (qt6-qtdeclarative or qt6-declarative-imports)
Requires: (qt6-qtbase or qt6-sql-sqlite)
Requires: (qt6-qtwayland or qt6-wayland)
Recommends: gnome-keyring
%description
Lists, steps, due dates, importance and links between tasks and memos.
Data is encrypted before it is sent to your own SFTP, WebDAV or Nextcloud
server, and shared with the Android and Windows app "Tâches et mémos".
%description -l fr
Listes, étapes, échéances, importance et liens entre tâches et mémos. Les
données sont chiffrées avant l'envoi sur votre serveur SFTP, WebDAV ou
Nextcloud, et partagées avec l'appli Android et Windows « Tâches et mémos ».
%install
cp -a $R/. %{buildroot}/
%files
$(cd $R && find . -type f | sed 's/^\.//')
FIN
rpmbuild -bb --quiet --define "_rpmdir /tmp/rpm" --define "_build_id_links none" \
  --define "__strip /bin/true" --define "_binary_payload w19.zstdio" /tmp/$NOM.spec
cp /tmp/rpm/$RA/*.rpm /sortie/
ls -l /sortie
