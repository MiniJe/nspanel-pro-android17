#!/usr/bin/env bash
# Compilează încărcătorul: kernelul Linux 6.18.63 cu exact patch-urile și
# configurația WallView (combinația probată de ei pe DTB-ul original), plus un
# ramdisk mic cu busybox, kexec și loader/init. Fără Wi-Fi, parole sau SSH.
#
# Rulează în containerul nspanel-ack: volumul nspanel17 în /work, folderul
# acesta în /p. Cu argumentul `ramdisk` nu mai recompilează kernelul.
set -euo pipefail

VERSION=6.18.63
LINUX_SHA=81764a545072d160748beff4d9de2e7d95aa9f16e8261110288f067a2cc61d71
WALLVIEW_REV=45099d5327b4b61c5906264af654db792fb41509
W=/work/loader
JOBS=${JOBS:-8}
CMDLINE="console=ttyS2,1500000n8 console=tty0 earlycon=uart8250,mmio32,0xff160000 rdinit=/init loglevel=7 panic=5 px30_dram_rate.boot_mhz=666"
# NUME=v2 scrie out/recovery-v2.img și out/loader-initramfs-v2.cpio.gz, fără să
# atingă imaginea deja probată pe panou (recovery-mylan.img).
NUME=${NUME:-mylan}
INITRD=/p/out/loader-initramfs.cpio.gz
[ "$NUME" = mylan ] || INITRD=/p/out/loader-initramfs-$NUME.cpio.gz
mkdir -p "$W" /p/out
cd "$W"

if [ ! -d wallview ]; then
    git init -q wallview
    git -C wallview remote add o https://github.com/bzumik1/wallview.git
    git -C wallview fetch -q --depth 1 o "$WALLVIEW_REV"
    git -C wallview checkout -q FETCH_HEAD
fi
[ "$(git -C wallview rev-parse HEAD)" = "$WALLVIEW_REV" ]

if [ ! -f linux/.mylan-patched ]; then
    [ -f linux.tar.xz ] ||
        curl -fsSL "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$VERSION.tar.xz" -o linux.tar.xz
    echo "$LINUX_SHA  linux.tar.xz" | sha256sum -c
    rm -rf linux && mkdir linux
    tar -xJf linux.tar.xz -C linux --strip-components=1
    for p in wallview/kernel/patches/*.patch; do
        (cd linux && GIT_CEILING_DIRECTORIES="$W" git apply "../$p")
        echo "aplicat $(basename "$p")"
    done
    touch linux/.mylan-patched
fi

if [ "${1:-}" != ramdisk ]; then
M=(make -C linux ARCH=arm64 LLVM=1 -j"$JOBS")
"${M[@]}" -s defconfig
(cd linux && scripts/kconfig/merge_config.sh -m -Q .config ../wallview/kernel/config/*.config > /dev/null)
"${M[@]}" -s olddefconfig
for need in KEXEC PROC_KCORE BLK_DEV_INITRD EFI_PARTITION MMC_DW_ROCKCHIP; do
    grep -q "^CONFIG_$need=y" linux/.config || { echo "lipsește CONFIG_$need" >&2; exit 1; }
done
"${M[@]}" -s Image
cp linux/arch/arm64/boot/Image /p/out/loader-Image
cp linux/.config /p/out/loader-config
fi

# busybox din Debian și kexec compilat static din sursa Debian (ambele verificate
# de apt). Pachetul kexec-tools gata făcut cere bibliotecile Xen.
if [ ! -x tools/kexec ] || [ ! -x tools/busybox ]; then
    rm -rf tools debs && mkdir -p tools debs
    dpkg --add-architecture arm64
    sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/debian.sources
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends gcc-aarch64-linux-gnu libc6-dev-arm64-cross dpkg-dev autoconf automake > /dev/null
    (cd debs && apt-get -o APT::Sandbox::User=root download -qq busybox-static:arm64 && dpkg -x busybox-static_*.deb root)
    cp debs/root/usr/bin/busybox tools/busybox
    (cd debs && apt-get -o APT::Sandbox::User=root source -qq kexec-tools > /dev/null)
    (
        cd debs/kexec-tools-*/
        [ -x configure ] || ./bootstrap
        ./configure --host=aarch64-linux-gnu --without-xen --without-zlib --without-lzma --without-zstd \
            LDFLAGS=-static BUILD_CC=gcc > /dev/null
        make -s -j"$JOBS" build/sbin/kexec
        aarch64-linux-gnu-strip -o "$W/tools/kexec" build/sbin/kexec
    )
fi
for f in tools/busybox tools/kexec; do
    file "$f" | grep -q 'ARM aarch64' || { echo "$f nu e pentru arm64" >&2; exit 1; }
    ! llvm-readelf -d "$f" | grep -q NEEDED || { echo "$f nu e static" >&2; exit 1; }
done
R=$(mktemp -d)
mkdir -p "$R/bin"
cp tools/busybox tools/kexec "$R/bin/"
install -m 0755 /p/loader/init "$R/init"
! grep -q $'\r' "$R/init" || { echo "init are CRLF" >&2; exit 1; }
(cd "$R" && find . | LC_ALL=C sort | cpio -o -H newc --owner=0:0 --quiet | gzip -9n) > "$INITRD"
rm -rf "$R"

python3 -I /p/pack.py loader --kernel /p/out/loader-Image --ramdisk "$INITRD" \
    --stock-dtb /p/out/stock.dtb --cmdline "$CMDLINE" --out "/p/out/recovery-$NUME.img"
grep -E '^CONFIG_(VIRTIO_BLK|VIRTIO_MMIO|VIRTIO_PCI|SERIAL_AMBA_PL011|PCI_HOST_GENERIC|SERIAL_AMBA_PL011_CONSOLE)=' linux/.config || true
echo gata
