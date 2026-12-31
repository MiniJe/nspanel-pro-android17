#!/usr/bin/env python3
"""Pornește Android 17 în QEMU pe un disc cu tabela de partiții a panoului și
verifică ce zone atinge. Ramdiskul, sistemul și /data sunt cele care se scriu pe
panou; kernelul are în plus discul virtual, iar DTB-ul e cel al QEMU.

test_android.py [secunde]    rulează în nspanel-test, cu /p și /b montate

Oprirea e bruscă, ca o pană de curent. Condiția cerută: partea de cache a
Android 8.1 (primii 32 MiB) și toate partițiile neprevăzute rămân identice.
"""
import hashlib
import os
import re
import struct
import subprocess
import sys

sys.path.insert(0, "/p")
import pack

LIMIT = int(sys.argv[1]) if len(sys.argv) > 1 else 240
HEAD, TAIL = "/b/raw/emmc-head-sectors-0-16383.bin", 15269888
DISK = "/tmp/disk.img"
head = pack.read(HEAD)
start, count, size = struct.unpack_from("<QII", head, 512 + 72)
parts = {}
for i in range(count):
    e = head[start * 512 + i * size:(start * 512) + (i + 1) * size]
    a, b = struct.unpack_from("<QQ", e, 32)
    name = e[56:128].decode("utf-16le").rstrip("\0")
    if a:
        parts[name] = (a * 512, (b + 1) * 512)
CONTENT = dict(stback="/p/out/super-mylan.img", cache="/p/out/cache-proba.img", metadata="/b/partitions/metadata.img",
               misc="/b/partitions/misc.img", frp="/b/partitions/frp.img", security="/b/partitions/security.img")
with open(DISK, "wb") as f:
    f.write(head)
    for name, path in CONTENT.items():
        f.seek(parts[name][0])
        with open(path, "rb") as src:
            while chunk := src.read(1 << 24):
                f.write(chunk)
    f.truncate(TAIL * 512)


def digest(a, b):
    h = hashlib.sha256()
    with open(DISK, "rb") as f:
        while a < b:
            # zonele nescrise sunt găuri: se sar repede
            try:
                data = os.lseek(f.fileno(), a, os.SEEK_DATA)
            except OSError:
                data = b
            data = min(data, b)
            if data > a:
                h.update(b"gol%d" % (data - a) if data - a > 1 << 24 else b"\0" * (data - a))
                a = data
                continue
            f.seek(a)
            chunk = f.read(min(1 << 24, b - a))
            h.update(chunk)
            a += len(chunk)
    return h.hexdigest()


def zones():
    z = {n: digest(*p) for n, p in parts.items() if n != "cache"}
    a, b = parts["cache"]
    z["cache: Android 8.1"] = digest(a, a + (32 << 20))
    z["cache: Android 17"] = digest(a + (32 << 20), b)
    z["tabela de partiții"] = digest(0, 34 * 512)
    return z


_, ramdisk, _, cmdline, _ = pack.unpack(pack.read("/p/out/backup-mylan.img"))
with open("/tmp/ramdisk", "wb") as f:
    f.write(ramdisk)
drop = ("earlycon", "console", "loglevel", "nmi_watchdog", "softlockup_panic", "watchdog.open_timeout")
words = [w for w in cmdline.split() if w.split("=")[0] not in drop and not w.startswith("sysctl.kernel.")]
cmdline = " ".join(words).replace("ff390000.mmc", "a003e00.virtio_mmio") + " console=ttyAMA0 loglevel=7 androidboot.serialno=PROBA"
before = zones()
run = ["qemu-system-aarch64", "-M", "virt,gic-version=2", "-cpu", "cortex-a35", "-m", "2048", "-smp", "4", "-nographic",
       "-no-reboot", "-kernel", "/p/out/a17-qemu-Image", "-initrd", "/tmp/ramdisk", "-append", cmdline,
       "-drive", f"file={DISK},format=raw,if=none,id=d,cache=unsafe", "-device", "virtio-blk-device,drive=d"]
with open("/tmp/serial.txt", "wb") as out:
    try:
        subprocess.run(run, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT, timeout=LIMIT)
        print("QEMU s-a oprit singur")
    except subprocess.TimeoutExpired:
        print(f"oprit brusc după {LIMIT} s")
after = zones()
text = pack.read("/tmp/serial.txt").decode(errors="replace")
for line in re.findall(r".*(?:data_proba|/data,type|target=/data|verity on|init: Loading SELinux|init second stage|Kernel panic|Service 'zygote'|starting service 'zygote'|post-fs-data|Failed to mount|partition\(s\) not found).*", text)[:30]:
    print("  ", line[:200].strip())
changed = {n for n in before if before[n] != after[n]}
allowed = {"cache: Android 17", "metadata", "misc"}
print("zone schimbate:", ", ".join(sorted(changed)) or "niciuna")
a, b = parts["metadata"]
with open(DISK, "rb") as f:
    f.seek(a)
    open("/tmp/metadata.img", "wb").write(f.read(b - a))
features = subprocess.run("dumpe2fs -h /tmp/metadata.img 2>/dev/null | grep 'Filesystem features:'", shell=True, capture_output=True, text=True).stdout
print("metadata:", features.split(":")[-1].strip())
mounted = "cache: Android 17" in changed
ok = mounted and changed <= allowed and "verity" not in features
print("OK" if ok else "ESEC", "| /data folosită:", mounted, "| zone neprevăzute:", sorted(changed - allowed) or "niciuna")
if os.path.isdir("/o"):
    os.replace("/tmp/serial.txt", "/o/serial.txt") if os.stat("/o").st_dev == os.stat("/tmp").st_dev else open("/o/serial.txt", "wb").write(text.encode())
sys.exit(not ok)
