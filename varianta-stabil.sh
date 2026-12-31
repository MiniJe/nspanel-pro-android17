#!/usr/bin/env bash
# Imaginea de probă „stabil”: kernelul recompilat (compileaza-kernel.sh, cu driverul
# tactil reparat) și repausul adânc al nucleelor scos din DTB. Nu atinge panoul.
#
# Pornește de la backup-mylan.img, verificată deja: ramdiskul și linia de comandă
# rămân identice; din DTB dispare doar „cpu-idle-states” de la cele 4 nuclee, deci
# rămâne numai WFI (ca la „stari-repaus.sh usor”, dar de la pornire). Scrie
# out/backup-stabil.img și out/PROBA-stabil-SHA256SUMS (recovery, super și cache
# neschimbate). Se scrie cu VARIANTA=stabil MYLAN_ACORD=da proba.sh schimba.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
docker run --rm --network none --mount type=volume,src=nspanel17,dst=/work,volume-subpath=repo,readonly \
	-v "$HERE:/p" nspanel-ack bash -euo pipefail -c '
cd /p/out
sha256sum -c --quiet PROBA-SHA256SUMS
K=/work/kernel/out/Image
(cd /work/kernel/out && sha256sum -c --quiet SHA256SUMS)
grep -q "touches, report ignored" $K || { echo "kernelul nu are reparația driverului tactil" >&2; exit 1; }
python3 -I - <<PY
import sys
sys.path.insert(0, "/p")
import pack
k, r, dtb, c, _ = pack.unpack(pack.read("backup-mylan.img"))
open("/tmp/vechi.dtb", "wb").write(dtb)
PY
cp /tmp/vechi.dtb /tmp/nou.dtb
for n in $(fdtget -l /tmp/nou.dtb /cpus | grep "^cpu@"); do
	fdtget -t x /tmp/nou.dtb /cpus/$n cpu-idle-states >/dev/null
	fdtput -d /tmp/nou.dtb /cpus/$n cpu-idle-states
done
dtc -I dtb -O dts -s /tmp/vechi.dtb 2>/dev/null >/tmp/vechi.dts
dtc -I dtb -O dts -s /tmp/nou.dtb 2>/dev/null >/tmp/nou.dts
diff /tmp/vechi.dts /tmp/nou.dts >/tmp/dif || true
! grep -q "^>" /tmp/dif || { echo "DTB-ul nou are rânduri în plus" >&2; exit 1; }
[ "$(grep -c "^<" /tmp/dif)" = 4 ] || { echo "nu s-au șters exact 4 rânduri" >&2; exit 1; }
[ "$(grep "^<" /tmp/dif | grep -c "cpu-idle-states = ")" = 4 ] || { echo "s-a șters altceva" >&2; exit 1; }
echo "DTB: șterse 4 rânduri cpu-idle-states, nimic altceva"
python3 -I - <<PY
import hashlib, sys
sys.path.insert(0, "/p")
import pack
old = pack.read("backup-mylan.img")
k0, r, _, c, _ = pack.unpack(old)
k = pack.read("$K")
assert k != k0, "kernelul e cel vechi"
dtb = pack.read("/tmp/nou.dtb")
raw = pack.build(k, r, dtb, c, pack.slot_id(k, r, dtb, c), old[48:64].rstrip(b"\0"))
pack.check("slot", raw)
k2, r2, d2, c2, _ = pack.unpack(raw)
assert (k2, r2, d2, c2) == (k, r, dtb, c)
print("kernel", hashlib.sha256(k).hexdigest()[:16], "ramdisk și linia de comandă neschimbate")
raw += b"\0" * (len(old) - len(raw))
assert len(raw) == len(old)
open("backup-stabil.img", "wb").write(raw)
keep = dict(l.split()[::-1] for l in open("PROBA-SHA256SUMS"))
with open("PROBA-stabil-SHA256SUMS", "w", newline="\n") as f:
    f.write(f"{hashlib.sha256(raw).hexdigest()} *backup-stabil.img\n")
    for n in ("*recovery-mylan.img", "*super-mylan.img", "*cache-proba.img"):
        f.write(f"{keep[n]} {n}\n")
PY
sha256sum -c PROBA-stabil-SHA256SUMS'
