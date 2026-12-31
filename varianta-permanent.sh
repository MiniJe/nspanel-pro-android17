#!/usr/bin/env bash
# Imaginea „permanent” (etapa 2 a instalării permanente, 2026-12-29). Nu atinge panoul.
#
# Pornește de la backup-stabil.img, probată 8 ore pe panou: kernelul, ramdiskul și
# DTB-ul rămân identice. Se schimbă doar linia de comandă:
#   - dispare androidboot.fstab_suffix=nspanel_proba, deci Android 17 folosește
#     fstab.nspanel, cu /data în partiția `userdata` (3,7 GB), nu în zona de probă;
#   - apare mylan.permanent=1, pe care îl citește încărcătorul (loader/init, v2):
#     imaginea verificată se pornește oricâte încercări neconfirmate au fost.
# Scrie out/backup-permanent.img și out/PROBA-permanent-SHA256SUMS, iar pentru
# imaginea stabilă cu încărcătorul nou, out/PROBA-stabil-SHA256SUMS (cea veche
# rămâne în PROBA-stabil1-SHA256SUMS).
#
# ATENȚIE: backup-permanent.img nu se pornește înainte ca `userdata` să fie golită
# sau să conțină datele Android 17 (permanent.sh): altfel Android 17 ar monta
# datele Android 8.1.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
cd "$HERE/out"
sha256sum -c --quiet PROBA-stabil1-SHA256SUMS 2>/dev/null || {
	sha256sum -c --quiet PROBA-stabil-SHA256SUMS
	grep -q 'recovery-mylan.img$' PROBA-stabil-SHA256SUMS
	cp PROBA-stabil-SHA256SUMS PROBA-stabil1-SHA256SUMS
}
py -I - "$HERE" <<'PY'
import hashlib, sys
sys.path.insert(0, sys.argv[1])
import pack
SCOS, PUS = "androidboot.fstab_suffix=nspanel_proba", "mylan.permanent=1"
old = pack.read("backup-stabil.img")
k, r, dtb, c, _ = pack.unpack(old)
words = c.split()
assert words.count(SCOS) == 1 and PUS not in words, c
new = " ".join(w for w in words if w != SCOS) + " " + PUS
assert "fstab_suffix" not in new and "nspanel_proba" not in new
raw = pack.build(k, r, dtb, new, pack.slot_id(k, r, dtb, new), old[48:64].rstrip(b"\0"))
pack.check("slot", raw)
k2, r2, d2, c2, _ = pack.unpack(raw)
assert (k2, r2, d2) == (k, r, dtb) and c2 == new
raw += b"\0" * (len(old) - len(raw))
assert len(raw) == len(old)
open("backup-permanent.img", "wb").write(raw)
print("linia de comandă nouă:", new)
keep = dict(l.split()[::-1] for l in open("PROBA-stabil1-SHA256SUMS"))
h = lambda n: hashlib.sha256(pack.read(n)).hexdigest()
for name, slot in (("PROBA-permanent-SHA256SUMS", "backup-permanent.img"), ("PROBA-stabil-SHA256SUMS", "backup-stabil.img")):
    with open(name, "w", newline="\n") as f:
        f.write(f"{h(slot)} *{slot}\n{h('recovery-v2.img')} *recovery-v2.img\n")
        for n in ("*super-mylan.img", "*cache-proba.img"):
            f.write(f"{keep[n]} {n}\n")
PY
py -I "$HERE/pack.py" check loader recovery-v2.img --stock-dtb stock.dtb | head -1
for f in PROBA-permanent-SHA256SUMS PROBA-stabil-SHA256SUMS PROBA-stabil1-SHA256SUMS; do sha256sum -c --quiet "$f" && echo "$f: corect"; done
