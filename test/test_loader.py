#!/usr/bin/env python3
"""Probează încărcătorul în QEMU (arm64 virt), pe un disc cu tabela de
partiții din copia panoului. Imaginea din `backup` are, în locul lui Android,
un ramdisk care spune că a pornit și ce linie de comandă a primit.

Nu probează hardware-ul PX30 și nici U-Boot; doar logica din loader/init.
"""
import concurrent.futures as cf
import glob
import hashlib
import os
import re
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, "/p")
import pack

HEAD = "/b/raw/emmc-head-sectors-0-16383.bin"
SECTORS = 15269888
PARTS = dict(misc=(32768, 40959), boot=(139264, 204799), recovery=(204800, 335871),
             backup=(335872, 565247), cache=(573440, 1359871))
KERNEL = pack.read("/p/out/loader-Image")
# INITRD=<fișier din out/> alege alt ramdisk al încărcătorului (build-loader.sh cu NUME=...).
LOADER_INITRD = "/p/out/" + os.environ.get("INITRD", "loader-initramfs.cpio.gz")
SERIAL = "androidboot.serialno=PROBA123"
BCB = b"boot-recovery".ljust(32, b"\0")
BCB_OFFSET = 16384


def slot_ramdisk(work):
    """busybox-ul din încărcător, cu alt init."""
    root = os.path.join(work, "root")
    os.makedirs(root)
    subprocess.run(f"cd {root} && zcat {LOADER_INITRD} | cpio -id --quiet", shell=True, check=True)
    with open(root + "/init", "w") as f:
        f.write("#!/bin/busybox sh\n/bin/busybox --install -s /bin\nmkdir -p /proc /dev\nmount -t proc proc /proc\n"
                "mount -t devtmpfs dev /dev\nexec >/dev/console 2>&1\n"
                "echo \"SLOT-PORNIT [$(cat /proc/cmdline)]\"\nsync\npoweroff -f\n")
    out = os.path.join(work, "slot.cpio.gz")
    subprocess.run(f"cd {root} && find . | cpio -o -H newc --quiet | gzip > {out}", shell=True, check=True)
    return pack.read(out)


def make_slot(ramdisk, dtb, kernel=KERNEL, extra=""):
    cmd = "console=ttyAMA0 rdinit=/init " + " ".join(f"umplutura.{i}=valoare{i}" for i in range(30)) + extra + " androidboot.capat=da"
    assert 512 < len(cmd) < 1500
    return pack.build(kernel, ramdisk, dtb, cmd, pack.slot_id(kernel, ramdisk, dtb, cmd), b"proba"), cmd


def tries(n):
    return b"" if n is None else f"MYLAN-TRIES={n}".encode()


def run(name, slot, start_tries, limit=240, spare=None):
    with tempfile.TemporaryDirectory() as work:
        disk = work + "/disk.img"
        with open(disk, "wb") as f:
            f.write(pack.read(HEAD))
            f.truncate(SECTORS * 512)
            # Comanda stă unde o citește U-Boot: la 16 KiB în misc (pornire-automata.sh).
            f.seek(PARTS["misc"][0] * 512 + BCB_OFFSET)
            f.write(BCB)
            f.seek((PARTS["misc"][0] + 2046) * 512)
            f.write(tries(start_tries))
            for p in ("boot", "recovery"):
                f.seek(PARTS[p][0] * 512)
                f.write(p.encode() * 1000)
            f.seek(PARTS["backup"][0] * 512)
            f.write(slot)
            if spare:   # a doua copie a sistemului, la începutul partiției cache
                f.seek(PARTS["cache"][0] * 512)
                f.write(spare)

        def digest(part):
            a, b = PARTS[part]
            with open(disk, "rb") as f:
                f.seek(a * 512)
                return hashlib.sha256(f.read((b - a + 1) * 512)).hexdigest()

        def gpt():
            with open(disk, "rb") as f:
                return hashlib.sha256(f.read(16384 * 512)).hexdigest()

        before = {p: digest(p) for p in ("boot", "recovery", "backup", "cache")} | {"gpt": gpt()}
        cmdline = (
            ["qemu-system-aarch64", "-M", "virt,gic-version=2", "-cpu", "cortex-a35", "-m", "1024", "-smp", "2",
             "-nographic", "-no-reboot", "-kernel", "/p/out/loader-Image", "-initrd", LOADER_INITRD,
             "-append", f"console=ttyAMA0 rdinit=/init panic=5 storagemedia=emmc {SERIAL} androidboot.mode=emmc",
             "-drive", f"file={disk},format=raw,if=none,id=d", "-device", "virtio-blk-device,drive=d"])
        try:
            stdout = subprocess.run(cmdline, stdin=subprocess.DEVNULL, capture_output=True, timeout=limit).stdout
        except subprocess.TimeoutExpired as e:
            stdout = (e.stdout or b"") + b"\nTIMP EXPIRAT"
        out = stdout.decode(errors="replace")
        after = {p: digest(p) for p in ("boot", "recovery", "backup", "cache")} | {"gpt": gpt()}
        with open(disk, "rb") as f:
            f.seek(PARTS["misc"][0] * 512)
            misc = f.read(4 << 20)
        m = re.search(r"SLOT-PORNIT \[.*androidboot\.mylan_slot=(\w+)", out)
        return dict(name=name, out=out, same=before == after, din=m.group(1) if m else "", bcb=misc[BCB_OFFSET:BCB_OFFSET + 32] == BCB, gol=misc[:32768] == bytes(32768),
                    tries=misc[2046 * 512:2047 * 512].rstrip(b"\0").decode(),
                    log=misc[4096 * 512:4096 * 512 + 4000].decode(errors="replace"))


def main():
    work = tempfile.mkdtemp()
    dtb_path = work + "/virt.dtb"
    subprocess.run(["qemu-system-aarch64", "-M", f"virt,gic-version=2,dtb-randomness=off,dumpdtb={dtb_path}", "-cpu", "cortex-a35",
                    "-m", "1024", "-smp", "2", "-nographic"], check=True, capture_output=True)
    good, cmd = make_slot(slot_ramdisk(work), pack.read(dtb_path))
    pack.check("slot", good)
    broken = bytearray(good)
    broken[len(KERNEL) // 2] ^= 1
    swapped = bytearray(good)
    swapped[70] ^= 1    # un caracter din linia de comandă
    huge = bytearray(good)
    struct.pack_into("<I", huge, 16, 0x7FFFFFFF)

    boots = lambda n: lambda r: (f"SLOT-PORNIT [{cmd}" in r["out"] and SERIAL in r["out"].split("SLOT-PORNIT")[1]
                                 and r["bcb"] and r["tries"] == f"MYLAN-TRIES={n}")
    stock = lambda why: lambda r: ("SLOT-PORNIT" not in r["out"] and r["gol"]
                                   and r["tries"] == "MYLAN-TRIES=0" and why in r["log"])
    perm, cmd_perm = make_slot(slot_ramdisk(tempfile.mkdtemp()), pack.read(dtb_path), extra=" mylan.permanent=1")
    perm_broken = bytearray(perm)
    perm_broken[len(KERNEL) // 2] ^= 1
    perm_boots = lambda n, din="backup": lambda r: (f"SLOT-PORNIT [{cmd_perm}" in r["out"] and r["bcb"]
                                                    and r["din"] == din and r["tries"] == f"MYLAN-TRIES={n}")
    P, PB, G = bytes(perm), bytes(perm_broken), bytes(good)
    cases = [
        ("permanentă, prima pornire", bytes(perm), None, perm_boots(1)),
        ("permanentă, trei porniri neconfirmate", bytes(perm), 3, perm_boots(4)),
        ("permanentă, 57 de porniri neconfirmate", bytes(perm), 57, perm_boots(58)),
        ("permanentă, contor la capăt", bytes(perm), 99, perm_boots(99)),
        ("permanentă, un bit schimbat în kernel", bytes(perm_broken), 5, stock("suma de control")),
        ("rezervă: prima stricată", PB, None, perm_boots(1, "cache"), 240, P),
        ("rezervă: prima goală", b"\0" * 4096, 1, perm_boots(2, "cache"), 240, P),
        ("rezervă: prima bună, pornire obișnuită", P, None, perm_boots(1, "backup"), 240, P),
        ("rezervă: patru porniri neconfirmate", P, 3, perm_boots(4, "cache"), 240, P),
        ("rezervă stricată, prima bună", P, 2, perm_boots(3, "backup"), 240, PB),
        ("rezervă stricată, patru porniri neconfirmate", P, 3, perm_boots(4, "backup"), 240, PB),
        ("rezervă și prima stricate", PB, None, stock("nicio imagine"), 240, PB),
        ("rezervă de probă, prima stricată", PB, None, stock("nu e permanentă"), 240, G),
        ("rezervă permanentă, prima de probă, patru porniri", G, 3, perm_boots(4, "cache"), 240, P),
        ("imagine bună, prima pornire", bytes(good), None, boots(1)),
        ("imagine bună, a treia pornire", bytes(good), 2, boots(3)),
        ("trei porniri neconfirmate", bytes(good), 3, stock("fără confirmare")),
        ("un bit schimbat în kernel", bytes(broken), None, stock("suma de control")),
        ("linie de comandă schimbată", bytes(swapped), None, stock("suma de control")),
        ("partiție goală", b"\0" * 4096, None, stock("fără imagine")),
        ("mărime absurdă în antet", bytes(huge), None, stock("mărime greșită")),
    ]
    # Kernelul Android 17 adevărat, când e compilat (/p/out/a17-*). Cu DTB-ul
    # panoului nu poate porni în QEMU; se verifică doar că kexec îl încarcă și sare.
    if os.path.exists("/p/out/a17-Image"):
        a17, dtb17 = pack.read("/p/out/a17-Image"), pack.read("/p/out/a17.dtb")
        ram = slot_ramdisk(tempfile.mkdtemp())
        real, _ = make_slot(ram, pack.read(dtb_path), a17)
        panel, _ = make_slot(ram, dtb17, a17)
        cases += [
            ("kernelul Android 17, DTB QEMU", real, None, boots(1)),
            ("kernelul Android 17, DTB-ul panoului", panel, None, lambda r: (
                "imagine verificată" in r["log"] and "kexec nu" not in r["out"] and "revin" not in r["out"]
                and r["bcb"] and r["tries"] == "MYLAN-TRIES=1"), 100),
        ]
    # Imaginea care se scrie pe panou, exact cum e; test_loader.py <text> alege cazurile.
    final = cases[-1][3]
    for path in sorted(glob.glob("/p/out/backup-*.img")):
        name = os.path.basename(path)
        cases.append((f"imaginea finală {name}", pack.read(path), None, final, 150))
    cases = [c for c in cases if len(sys.argv) < 2 or sys.argv[1] in c[0]]
    bad = 0
    with cf.ThreadPoolExecutor(9) as pool:
        jobs = [(c, pool.submit(run, c[0], c[1], c[2], *c[4:])) for c in cases]
        for (name, _, _, ok, *_), job in jobs:
            r = job.result()
            good_run = ok(r) and r["same"]
            bad += not good_run
            print("OK  " if good_run else "ESEC", name, f"| din {r['din']}" if r["din"] else "| nepornită", "| BCB păstrat" if r["bcb"] else "| BCB șters",
                  "|", r["tries"] or "fără contor", "| restul discului neschimbat" if r["same"] else "| DISC MODIFICAT")
            if not good_run:
                print(r["out"][-2500:], "\n--- jurnal\n", r["log"][:800])
    sys.exit(bool(bad))


main()
