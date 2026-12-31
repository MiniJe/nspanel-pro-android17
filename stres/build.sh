#!/usr/bin/env bash
# Compilează stressapptest (sursa din arborele AOSP, volumul nspanel17) ca program
# static arm64: același fișier merge și pe Android 17, și pe 8.1. Nu atinge panoul.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
docker build -q -t nspanel-stres "$HERE" >/dev/null
docker run --rm -v "$HERE/../out:/o" -v "$HERE:/h:ro" \
	--mount type=volume,src=nspanel17,dst=/w,readonly nspanel-stres bash -euo pipefail -c '
cp -r /w/repo/aosp/aosptree17/external/stressapptest /tmp/s
cd /tmp/s
chmod +x configure config.guess config.sub install-sh missing depcomp
./configure --host=aarch64-linux-gnu --with-static CXXFLAGS="-O3 -DCHECKOPTS -include cstdint" LDFLAGS=-static >/tmp/conf.log || { tail -20 /tmp/conf.log; exit 1; }
grep -E "AARCH64|define HAVE_LIBAIO" src/stressapptest_config.h
make -j12 >/tmp/make.log 2>&1 || { grep -nE "error|undefined|cannot find" /tmp/make.log | head -20; exit 1; }
aarch64-linux-gnu-strip -o /o/stressapptest src/stressapptest
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -static -pthread -s -o /o/repaus /h/repaus.c
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -static -s -o /o/pastrare /h/pastrare.c
file /o/stressapptest /o/repaus; sha256sum /o/stressapptest
echo "--- curat"; qemu-aarch64 /o/stressapptest -s 5 -M 64 -m 2 -W | tail -n 4
echo "--- cu erori injectate"; qemu-aarch64 /o/stressapptest -s 5 -M 64 -m 2 -W --force_errors | tail -n 6 || true'
