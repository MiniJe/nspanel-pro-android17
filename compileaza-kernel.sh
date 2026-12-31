#!/usr/bin/env bash
# Recompilează kernelul cu corecțiile din kernel-patches/. Nu atinge panoul.
#
# Copiază corecțiile în kernel/patches din volumul de compilare și rulează
# kernel/build.sh de acolo (fără rețea: sursele sunt deja descărcate), care aplică
# o singură dată fiecare corecție și compilează doar ce s-a schimbat. Rezultatul e
# kernel/out/Image din volum; imaginea pentru panou o face varianta-stabil.sh.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
docker run --rm --network none --mount type=volume,src=nspanel17,dst=/work,volume-subpath=repo \
	-v "$HERE:/p:ro" -w /work/kernel nspanel-ack bash -euo pipefail -c '
git config --global --add safe.directory "*"
cp /p/kernel-patches/*.patch patches/
sha256sum out/Image | sed "s/^/înainte: /"
./build.sh 2>&1 | grep -vE "^\[kernel\] already applied|^make|^  (GEN|CALL|CHK|UPD|DESCEND|INSTALL|HOSTCC|HOSTLD|SYNC) " | tail -n 40
sha256sum out/Image | sed "s/^/după:    /"
strings out/Image | grep -m1 "^Linux version"'
