#!/usr/bin/env bash
# Compilează uneltele tinyalsa (sursa din arborele AOSP, volumul nspanel17) ca programe
# statice arm64: tinymix, tinyplay, tinycap, tinypcminfo. Imaginea Android 17 de pe panou
# nu le are. Nu atinge panoul. Rezultatul ajunge în out/.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
docker build -q -t nspanel-stres "$HERE/../stres" >/dev/null
docker run --rm -v "$HERE/../out:/o" \
	--mount type=volume,src=nspanel17,dst=/w,readonly nspanel-stres bash -euo pipefail -c '
cp -r /w/repo/aosp/aosptree17/external/tinyalsa /tmp/t
cd /tmp/t
LIB="pcm.c pcm_hw.c pcm_plugin.c mixer.c mixer_hw.c mixer_plugin.c snd_utils.c"
for u in tinymix tinyplay tinycap tinypcminfo; do
	aarch64-linux-gnu-gcc -O2 -static -s -Iinclude -D_GNU_SOURCE "-D__unused=__attribute__((unused))" -o /o/$u $u.c $LIB -ldl 2>/tmp/$u.log \
		|| { grep -nE "error|undefined" /tmp/$u.log | head -20; exit 1; }
done
cd /o; file tinymix | cut -c1-90; sha256sum tinymix tinyplay tinycap tinypcminfo
qemu-aarch64 ./tinypcminfo 2>&1 | head -3 || true'
