#!/bin/sh
# Fabrique les paquets .deb et .rpm pour téléphones Linux 64 bits (ARM64).
#
#   paquets/compiler.sh [dossier de sortie] [arm64|amd64]
#
# Compilation dans Ubuntu 22.04 (glibc 2.35, Qt 6.2) : le programme marche
# ainsi sur Debian 12 / PureOS Crimson et sur tout système plus récent.
# Il faut Docker ; sur un PC, l'émulation ARM se prépare une fois avec :
#   docker run --privileged --rm tonistiigi/binfmt --install arm64
set -e
ICI=$(cd "$(dirname "$0")/.." && pwd)
SORTIE=${1:-$ICI/../build/linux-mobile}
ARCH=${2:-arm64}
mkdir -p "$SORTIE"
SORTIE=$(cd "$SORTIE" && pwd)
exec ${DOCKER:-docker} run --rm --platform "linux/$ARCH" $OPTIONS_DOCKER \
  -v "$ICI:/source:ro" -v "$SORTIE:/sortie" -v "taches-memos-compilation-$ARCH:/compilation" \
  "${IMAGE:-ubuntu:22.04}" sh /source/paquets/dans-conteneur.sh
