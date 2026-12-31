#!/usr/bin/env python3
"""Împachetează și verifică imaginile pentru varianta în două etape.

loader  imaginea pentru `recovery`: antet v0, DTB-ul original la blocul 13 al
        imaginii de resurse (acolo îl caută U-Boot-ul din fabrică)
slot    imaginea pentru `backup`, citită de loader/init: kernelul și ramdiskul
        din boot-v0-stback.img, DTB-ul mainline simplu în loc de resurse,
        linia de comandă întreagă (bootargs din DTB + antet + --extra) și
        SHA-256 în câmpul id
check   verifică una dintre ele
stock-dtb  scoate DTB-ul original din boot.img al copiei
"""
import argparse
import hashlib
import struct
import sys

PAGE, BLOCK, DTB_BLOCK = 2048, 512, 13
HEADER = "<8s10I16s512s32s1024s"
ADDR = dict(kernel=0x10008000, ramdisk=0x11000000, second=0x10F00000, tags=0x10000100)
FDT_MAGIC = b"\xd0\x0d\xfe\xed"
LIMIT = {"loader": 64 << 20, "slot": 112 << 20}


def read(path):
    with open(path, "rb") as f:
        return f.read()


def pad(data, size):
    return data + b"\0" * (-len(data) % size)


def unpack(raw):
    f = struct.unpack_from(HEADER, raw)
    if f[0] != b"ANDROID!" or f[8] != PAGE or f[9] != 0:
        sys.exit("nu e o imagine de pornire v0 cu pagini de 2048")
    parts, offset = [], PAGE
    for size in (f[1], f[3], f[5]):
        part = raw[offset:offset + size]
        if len(part) != size:
            sys.exit("imagine trunchiată")
        parts.append(part)
        offset += size + (-size % PAGE)
    cmdline = (f[12].rstrip(b"\0") + f[14].rstrip(b"\0")).decode()
    return (*parts, cmdline, f[13])


def build(kernel, ramdisk, second, cmdline, ident, name):
    c = cmdline.encode()
    if len(c) > 512 + 1023:
        sys.exit(f"linia de comandă are {len(c)} octeți, peste limită")
    header = struct.pack(HEADER, b"ANDROID!", len(kernel), ADDR["kernel"], len(ramdisk),
                         ADDR["ramdisk"], len(second), ADDR["second"], ADDR["tags"], PAGE, 0, 0,
                         name, c[:512], ident, c[512:])
    return b"".join(pad(p, PAGE) for p in (header, kernel, ramdisk, second))


def resource(dtb):
    head = bytearray(BLOCK)
    head[0:4] = b"RSCE"
    head[8:11] = b"\1\1\1"
    struct.pack_into("<I", head, 12, 1)
    entry = bytearray(BLOCK)
    entry[0:4] = b"ENTR"
    entry[4:4 + 13] = b"rk-kernel.dtb"
    struct.pack_into("<II", entry, 260, DTB_BLOCK, len(dtb))
    return bytes(head + entry) + b"\0" * ((DTB_BLOCK - 2) * BLOCK) + pad(dtb, BLOCK)


def resource_dtb(res):
    if res[:4] != b"RSCE":
        sys.exit("fără imagine de resurse")
    for i in range(struct.unpack_from("<I", res, 12)[0]):
        e = res[(1 + i) * BLOCK:(2 + i) * BLOCK]
        if e[:4] == b"ENTR" and e[4:260].split(b"\0")[0] == b"rk-kernel.dtb":
            block, size = struct.unpack_from("<II", e, 260)
            dtb = res[block * BLOCK:block * BLOCK + size]
            if dtb[:4] != FDT_MAGIC:
                sys.exit("rk-kernel.dtb nu e un DTB")
            return block, dtb
    sys.exit("fără rk-kernel.dtb")


def bootargs(dtb):
    """chosen/bootargs, citit direct din DTB."""
    _, _, off_struct, off_strings = struct.unpack_from(">4I", dtb)
    pos, path = off_struct, []
    while True:
        token = struct.unpack_from(">I", dtb, pos)[0]
        pos += 4
        if token == 1:
            end = dtb.index(b"\0", pos)
            path.append(dtb[pos:end].decode())
            pos = (end + 4) & ~3
        elif token == 2:
            path.pop()
        elif token == 3:
            size, name = struct.unpack_from(">II", dtb, pos)
            pos += 8
            start = off_strings + name
            key = dtb[start:dtb.index(b"\0", start)]
            if path == ["", "chosen"] and key == b"bootargs":
                return dtb[pos:pos + size].rstrip(b"\0").decode()
            pos = (pos + size + 3) & ~3
        elif token == 9:
            sys.exit("DTB fără chosen/bootargs")


def slot_id(kernel, ramdisk, dtb, cmdline):
    return hashlib.sha256(kernel + ramdisk + dtb + cmdline.encode()).digest()


def kernel_ok(kernel):
    return kernel[56:60] == b"ARM\x64"


def check(kind, raw, stock=None):
    kernel, ramdisk, second, cmdline, ident = unpack(raw)
    if not kernel_ok(kernel):
        sys.exit("kernelul nu e o imagine arm64")
    if len(raw) > LIMIT[kind]:
        sys.exit(f"{len(raw)} octeți, peste partiție")
    if kind == "loader":
        block, dtb = resource_dtb(second)
        if block != DTB_BLOCK:
            sys.exit(f"DTB la blocul {block}, nu {DTB_BLOCK}")
        if stock is not None and dtb != stock:
            sys.exit("DTB-ul din încărcător nu e cel original")
    else:
        if second[:4] != FDT_MAGIC:
            sys.exit("slotul nu are DTB simplu")
        if b"kaslr-seed\0" in second:
            sys.exit("DTB-ul are kaslr-seed, pe care kexec îl refuză")
        if ident != slot_id(kernel, ramdisk, second, cmdline):
            sys.exit("SHA-256 nu se potrivește")
    print(f"{kind}: corect, {len(raw)} octeți, kernel {len(kernel)}, ramdisk {len(ramdisk)}")
    print(f"  linia de comandă ({len(cmdline)}): {cmdline}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    a = s.add_parser("loader")
    for n in ("kernel", "ramdisk", "stock-dtb", "cmdline", "out"):
        a.add_argument("--" + n, required=True)
    a = s.add_parser("slot")
    a.add_argument("--boot", required=True, help="boot-v0-stback.img")
    a.add_argument("--extra", default="")
    a.add_argument("--kernel", help="alt kernel decât cel din --boot (diagnostic)")
    a.add_argument("--dtb", help="alt DTB decât cel din --boot")
    a.add_argument("--drop", nargs="*", default=[], help="parametri scoși din linia de comandă")
    a.add_argument("--out", required=True)
    a = s.add_parser("check")
    a.add_argument("kind", choices=("loader", "slot"))
    a.add_argument("image")
    a.add_argument("--stock-dtb")
    a = s.add_parser("stock-dtb")
    a.add_argument("boot")
    a.add_argument("out")
    o = p.parse_args()

    if o.cmd == "check":
        check(o.kind, read(o.image), read(o.stock_dtb) if o.stock_dtb else None)
        return
    if o.cmd == "stock-dtb":
        dtb = resource_dtb(unpack(read(o.boot))[2])[1]
        with open(o.out, "wb") as f:
            f.write(dtb)
        print(f"{o.out}: {len(dtb)} octeți, sha256 {hashlib.sha256(dtb).hexdigest()}")
        return
    if o.cmd == "loader":
        stock = read(o.stock_dtb)
        kernel, ramdisk, second = read(o.kernel), read(o.ramdisk), resource(stock)
        if len(o.cmdline) >= 512:
            sys.exit("linia de comandă a încărcătorului e prea lungă")
        ident = hashlib.sha256(kernel + ramdisk + second).digest()
        raw = build(kernel, ramdisk, second, o.cmdline, ident, b"mylan-loader")
        check("loader", raw, stock)
    else:
        kernel, ramdisk, second, cmdline, _ = unpack(read(o.boot))
        dtb = read(o.dtb) if o.dtb else resource_dtb(second)[1]
        if o.kernel:
            kernel = read(o.kernel)
        words = [w for w in f"{bootargs(dtb)} {cmdline}".split() if w.split("=")[0] not in o.drop]
        full = " ".join(words + o.extra.split())
        raw = build(kernel, ramdisk, dtb, full, slot_id(kernel, ramdisk, dtb, full), b"mylan-slot")
        check("slot", raw)
    with open(o.out, "wb") as f:
        f.write(raw)


if __name__ == "__main__":
    main()
