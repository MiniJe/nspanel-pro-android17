#!/usr/bin/env bash
# Imaginea de probă cu placa video limitată definitiv la 200 MHz. Nu atinge panoul.
#
# Pornește de la backup-mylan.img, verificată deja, și șterge din DTB treptele de
# 300 și 400 MHz ale plăcii video; kernelul, ramdiskul și linia de comandă rămân
# identice. Scrie out/backup-gpu200.img și out/PROBA-gpu200-SHA256SUMS
# (cu recovery, super și cache neschimbate). Se scrie cu VARIANTA=gpu200 proba.sh schimba.
#
# BAZA=permanent NUME=permanent200 face același lucru pornind de la
# backup-permanent.img (etapa 2); aceea se scrie cu actualizeaza.sh, din Android 17.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
BAZA=${BAZA:-mylan}
NUME=${NUME:-gpu200}
SUME=PROBA-SHA256SUMS
[ "$BAZA" = mylan ] || SUME=PROBA-$BAZA-SHA256SUMS
docker run --rm --network none -e BAZA="$BAZA" -e NUME="$NUME" -e SUME="$SUME" -v "$HERE:/p" nspanel-ack bash -euo pipefail -c '
cd /p/out
sha256sum -c --quiet $SUME
python3 -I - <<PY
import sys
sys.path.insert(0, "/p")
import pack
k, r, dtb, c, _ = pack.unpack(pack.read("backup-$BAZA.img"))
open("/tmp/vechi.dtb", "wb").write(dtb)
PY
cp /tmp/vechi.dtb /tmp/nou.dtb
T=$(fdtget -t x /tmp/nou.dtb /gpu@ff400000 operating-points-v2)
N=
for n in $(fdtget -l /tmp/nou.dtb /); do
	[ "$(fdtget -t x /tmp/nou.dtb /$n phandle 2>/dev/null || true)" = "$T" ] && N=/$n
done
[ -n "$N" ] || { echo "nu găsesc tabela de trepte a plăcii video" >&2; exit 1; }
[ "$(fdtget -l /tmp/nou.dtb $N | sort | tr "\n" " ")" = "opp-200000000 opp-300000000 opp-400000000 " ] || { echo "trepte neașteptate în $N" >&2; exit 1; }
fdtput -r /tmp/nou.dtb $N/opp-300000000 $N/opp-400000000
echo "tabela $N: $(fdtget -l /tmp/nou.dtb $N | tr "\n" " ")"
dtc -I dtb -O dts -s /tmp/vechi.dtb 2>/dev/null >/tmp/vechi.dts
dtc -I dtb -O dts -s /tmp/nou.dtb 2>/dev/null >/tmp/nou.dts
diff /tmp/vechi.dts /tmp/nou.dts >/tmp/dif || true
grep -c "^<" /tmp/dif | sed "s/^/rânduri șterse: /"
! grep -q "^>" /tmp/dif || { echo "DTB-ul nou are rânduri în plus" >&2; exit 1; }
grep "^<" /tmp/dif | grep -vE "opp-[34]00000000 \{|opp-hz|opp-microvolt|^<\s*\};|^<\s*$" && { echo "s-a șters altceva" >&2; exit 1; }
python3 -I - <<PY
import hashlib, sys
sys.path.insert(0, "/p")
import pack
old = pack.read("backup-$BAZA.img")
k, r, _, c, _ = pack.unpack(old)
dtb = pack.read("/tmp/nou.dtb")
raw = pack.build(k, r, dtb, c, pack.slot_id(k, r, dtb, c), old[48:64].rstrip(b"\0"))
pack.check("slot", raw)
raw += b"\0" * (len(old) - len(raw))
assert len(raw) == len(old)
open("backup-$NUME.img", "wb").write(raw)
k2, r2, d2, c2, _ = pack.unpack(raw)
assert (k2, r2, c2) == (k, r, c) and d2 == dtb
with open("PROBA-$NUME-SHA256SUMS", "w", newline="\n") as f:
    f.write(f"{hashlib.sha256(raw).hexdigest()} *backup-$NUME.img\n")
    for l in open("$SUME"):
        if "*backup-" not in l:
            f.write(l)
PY
sha256sum -c PROBA-$NUME-SHA256SUMS'
