#!/usr/bin/env bash
# Kernelul de diagnostic: cel Android 17 plus earlycon-pram.c. Rulează în
# nspanel-ack, cu repo în /work și folderul acesta în /p. Kernelul bun
# (kernel/out/Image) și sursele lui rămân cum sunt.
set -euo pipefail
K=/work/kernel
S=$K/src/common/drivers/tty/serial
O=$K/out/kbuild-diag
[ -d "$O" ] || cp -a "$K/out/kbuild" "$O"
cp "$S/Makefile" /tmp/Makefile.bun
trap 'cp -p /tmp/Makefile.bun "$S/Makefile"; rm -f "$S/earlycon-pram.c"' EXIT
cp -p "$S/Makefile" /tmp/Makefile.bun
cp /p/diag/earlycon-pram.c "$S/"
echo 'obj-y += earlycon-pram.o' >> "$S/Makefile"
make -C "$K/src/common" O="$O" ARCH=arm64 LLVM=1 -j12 -s Image
cp "$O/arch/arm64/boot/Image" /p/out/a17-diag-Image
ls -l /p/out/a17-diag-Image
