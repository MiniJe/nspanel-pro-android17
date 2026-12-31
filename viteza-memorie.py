#!/usr/bin/env python3
"""Imaginile de probă cu altă viteză a memoriei (DDR). Nu atinge panoul.

viteza-memorie.py <MHz>     194, 328, 450 sau 528

Pornește de la recovery-mylan.img și backup-mylan.img, verificate deja, și schimbă
doar `px30_dram_rate.boot_mhz` din linia de comandă: kernelul, ramdiskul și DTB-ul
rămân identice. Se schimbă în amândouă: încărcătorul pune viteza, iar Android 17 o
găsește făcută și nu mai umblă la memorie. Scrie out/{recovery,backup}-<MHz>.img și
out/PROBA-<MHz>-SHA256SUMS.
"""
import hashlib
import os
import sys

import pack

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")
KEY = "px30_dram_rate.boot_mhz="
mhz = sys.argv[1] if len(sys.argv) == 2 else ""
if mhz not in ("194", "328", "450", "528"):
    sys.exit(__doc__)

known = {}
with open(f"{OUT}/PROBA-SHA256SUMS", encoding="ascii") as f:
    for line in f:
        digest, name = line.split()
        known[name.lstrip("*")] = digest
new = {}
for kind, part in (("loader", "recovery"), ("slot", "backup")):
    old = pack.read(f"{OUT}/{part}-mylan.img")
    if hashlib.sha256(old).hexdigest() != known[f"{part}-mylan.img"]:
        sys.exit(f"{part}-mylan.img nu e cea verificată")
    kernel, ramdisk, second, cmdline, ident = pack.unpack(old)
    if cmdline.count(KEY) != 1 or f"{KEY}666" not in cmdline.split():
        sys.exit(f"{part}: linie de comandă neașteptată")
    cmdline = cmdline.replace(f"{KEY}666", f"{KEY}{mhz}")
    if kind == "slot":
        ident = pack.slot_id(kernel, ramdisk, second, cmdline)
    raw = pack.build(kernel, ramdisk, second, cmdline, ident, old[48:64].rstrip(b"\0"))
    raw += b"\0" * (len(old) - len(raw))
    if len(raw) != len(old) or raw[pack.PAGE:] != old[pack.PAGE:]:
        sys.exit(f"{part}: s-a schimbat mai mult decât antetul")
    pack.check(kind, raw, pack.read(f"{OUT}/stock.dtb") if kind == "loader" else None)
    name = f"{part}-{mhz}.img"
    with open(f"{OUT}/{name}", "wb") as f:
        f.write(raw)
    new[name] = hashlib.sha256(raw).hexdigest()
    print(f"  {name}: diferă {sum(a != b for a, b in zip(raw[:pack.PAGE], old[:pack.PAGE]))} octeți, toți în antet")
for name in ("super-mylan.img", "cache-proba.img"):
    new[name] = known[name]
with open(f"{OUT}/PROBA-{mhz}-SHA256SUMS", "w", encoding="ascii", newline="\n") as f:
    f.writelines(f"{digest} *{name}\n" for name, digest in new.items())
