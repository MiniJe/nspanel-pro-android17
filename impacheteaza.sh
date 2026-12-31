#!/usr/bin/env bash
# După compilarea Android 17: face în out/ imaginile pentru proba.sh, fiecare
# completată cu zerouri până la mărimea partiției ei. Nu atinge panoul.
#
# Nu scrie PROBA-SHA256SUMS: acela se face abia după verificarea conținutului
# (README.md), iar fără el proba.sh refuză să scrie.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
rm -f "$HERE/out/PROBA-SHA256SUMS"
docker run --rm --mount type=volume,src=nspanel17,dst=/work,volume-subpath=repo \
	-v "$HERE:/p" -w /work nspanel-ack bash -euo pipefail -c '
aosp/repack-boot-v0.sh
P=aosp/aosptree17/out/target/product/nspanel
H=aosp/aosptree17/out/host/linux-x86/bin
if [ "$(head -c 4 $P/super.img | od -An -tx1 | tr -d " ")" = 3aff26ed ]; then
	$H/simg2img $P/super.img /p/out/super-mylan.img
else
	cp $P/super.img /p/out/super-mylan.img
fi
python3 -I /p/super_mylan.py /p/out/super-mylan.img
python3 -I /p/super_parts.py /p/out/super-mylan.img
bash /p/make-proba-data.sh /p/out/cache-proba.img
# Jurnalul de după o repornire: cu mărimile din proiect, kernelul rotunjește pmsg
# la 0x40000 și mută consola cu 64 KiB față de locul în care o caută Android 8.1.
cp kernel/out/rk-kernel-aosp.dtb /tmp/slot.dtb
N=/reserved-memory/ramoops@110000
fdtput -t x /tmp/slot.dtb $N reg 0 110000 0 e0000
fdtput -t x /tmp/slot.dtb $N pmsg-size 40000
python3 /p/pack.py slot --boot aosp/out/boot-v0-stback.img \
	--dtb /tmp/slot.dtb --extra androidboot.fstab_suffix=nspanel_proba --out /p/out/backup-mylan.img
python3 /p/pack.py check loader /p/out/recovery-mylan.img --stock-dtb /p/out/stock.dtb
fit() {
	[ "$(stat -c %s "$1")" -le "$2" ] || { echo "$1: peste partiție" >&2; exit 1; }
	truncate -s "$2" "$1"
}
fit /p/out/super-mylan.img 1073741824
fit /p/out/backup-mylan.img 117440512
fit /p/out/recovery-mylan.img 67108864
fit /p/out/cache-proba.img 402653184
ls -l /p/out'
