#!/usr/bin/env bash
# Kernelul Android 17 al panoului, plus discul virtual al QEMU. Doar pentru probe.
set -euo pipefail
K=/work/kernel; O=$K/out/kbuild-qemu
[ -d "$O" ] || cp -a "$K/out/kbuild" "$O"
"$K/src/common/scripts/config" --file "$O/.config" -e VIRTIO -e VIRTIO_MMIO -e VIRTIO_BLK -e VIRTIO_MENU
make -C "$K/src/common" O="$O" ARCH=arm64 LLVM=1 -s olddefconfig
grep -E "^CONFIG_VIRTIO_(BLK|MMIO)=" "$O/.config"
make -C "$K/src/common" O="$O" ARCH=arm64 LLVM=1 -j6 -s Image
cp "$O/arch/arm64/boot/Image" /p/out/a17-qemu-Image; ls -l /p/out/a17-qemu-Image
