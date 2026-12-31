#!/usr/bin/env python3
"""Adaptează tabela unei imagini super (liblp) la panoul nostru.

super_mylan.py <super.img>

1. Dispozitivul se numește `stback`, partiția din care pornește. init așteaptă
   orice dispozitiv din tabelă cu alt nume decât androidboot.super_partition;
   cu numele `super`, care nu există pe panou, se oprea după 10 s.
2. Al doilea dispozitiv, `cache`, dă de la 32 MiB încolo zona logică data_proba,
   adică /data. Primii 32 MiB, sistemul de fișiere al Android 8.1, nu apar în
   nicio zonă, deci Android 17 nu îi atinge.

Rescrie toate copiile tabelei, cu sumele refăcute. Rulat a doua oară, nu schimbă
nimic.
"""
import hashlib
import struct
import sys

SECTOR = 512
CACHE = 402653184
STOCK = 32 << 20            # și în make-proba-data.sh
PART, EXTENT, GROUP, DEVICE = "<36sIIII", "<QIQI", "<36sIQ", "<QIIQ36sI"


def sha(data):
    return hashlib.sha256(data).digest()


def table(m, hsize, i, fmt):
    off, count, size = struct.unpack_from("<III", m, 80 + 12 * i)
    assert size == struct.calcsize(fmt)
    return [struct.unpack_from(fmt, m, hsize + off + k * size) for k in range(count)]


def convert(m, max_size):
    magic, _, _, hsize = struct.unpack_from("<IHHI", m)
    tsize = struct.unpack_from("<I", m, 44)[0]
    assert magic == 0x414C5030
    assert sha(m[:12] + b"\0" * 32 + m[44:hsize]) == m[12:44]
    assert sha(m[hsize:hsize + tsize]) == m[48:80]
    parts, extents, groups, devices = (table(m, hsize, i, f) for i, f in enumerate((PART, EXTENT, GROUP, DEVICE)))

    first = devices[0]
    devices = [first[:4] + (b"stback",) + first[5:],
               (STOCK // SECTOR, 1 << 20, 0, CACHE, b"cache", 0)]
    if not any(p[0].rstrip(b"\0") == b"data_proba" for p in parts):
        free = [i for i, g in enumerate(groups) if g[2] == 0]
        assert free, "niciun grup fără limită de mărime"
        parts.append((b"data_proba", 0, len(extents), 1, free[0]))
        extents.append(((CACHE - STOCK) // SECTOR, 0, STOCK // SECTOR, 1))

    out, body = bytearray(m[:hsize]), b""
    for i, (rows, fmt) in enumerate(((parts, PART), (extents, EXTENT), (groups, GROUP), (devices, DEVICE))):
        struct.pack_into("<III", out, 80 + 12 * i, len(body), len(rows), struct.calcsize(fmt))
        body += b"".join(struct.pack(fmt, *r) for r in rows)
    struct.pack_into("<I", out, 44, len(body))
    out[48:80] = sha(body)
    out[12:44] = b"\0" * 32
    out[12:44] = sha(out)
    assert len(out) + len(body) <= max_size
    return bytes(out + body).ljust(max_size, b"\0")


with open(sys.argv[1], "r+b") as f:
    f.seek(4096)
    magic, _, _, max_size, slots, _ = struct.unpack("<II32sIII", f.read(52))
    assert magic == 0x616C4467
    for copy in range(2 * slots):
        f.seek(4096 * 3 + copy * max_size)
        new = convert(f.read(max_size), max_size)
        f.seek(4096 * 3 + copy * max_size)
        f.write(new)
    print(f"{2 * slots} copii ale tabelei rescrise")
