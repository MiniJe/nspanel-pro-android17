#!/usr/bin/env python3
"""Citește tabela unei imagini super (liblp) și îi verifică sumele.

super_parts.py <super.img> [folder]   cu folder, scoate și partițiile
"""
import hashlib
import struct
import sys

SECTOR = 512
with open(sys.argv[1], "rb") as f:
    head = f.read(1 << 20)
    f.seek(0, 2)
    image = f.tell()
    geo = head[4096:4096 + 52]
    magic, size, _, max_size, slots, block = struct.unpack("<II32sIII", geo)
    if magic != 0x616C4467 or hashlib.sha256(geo[:8] + b"\0" * 32 + geo[40:]).digest() != geo[8:40]:
        sys.exit("geometrie greșită")
    m = head[4096 * 3:4096 * 3 + max_size]
    magic, major, minor, hsize, _, tsize = struct.unpack_from("<IHHI32sI", m)
    if magic != 0x414C5030:
        sys.exit("antet greșit")
    if hashlib.sha256(m[:12] + b"\0" * 32 + m[44:hsize]).digest() != m[12:44]:
        sys.exit("suma antetului nu se potrivește")
    tables = m[hsize:hsize + tsize]
    if hashlib.sha256(tables).digest() != m[48:80]:
        sys.exit("suma tabelelor nu se potrivește")
    desc = [struct.unpack_from("<III", m, 80 + 12 * i) for i in range(4)]

    def rows(i, fmt):
        off, n, entry = desc[i]
        return [struct.unpack_from(fmt, tables, off + k * entry) for k in range(n)]

    print(f"liblp {major}.{minor}, {slots} sloturi, imagine {image}")
    for first, _, _, dev_size, name, _ in rows(3, "<QIIQ36sI"):
        print(f"dispozitiv {name.rstrip(bytes(1)).decode()}: {dev_size} octeți, date de la sectorul {first}")
        if dev_size > image and name.rstrip(bytes(1)) != b"cache":
            sys.exit("tabela cere mai mult decât are partiția")
    extents = rows(1, "<QIQI")
    for name, attrs, first, count, _ in rows(0, "<36sIIII"):
        name = name.rstrip(b"\0").decode()
        parts = extents[first:first + count]
        print(f"  {name}: {sum(e[0] for e in parts) * SECTOR} octeți, {count} extenturi")
        out = open(f"{sys.argv[2]}/{name}.img", "wb") if len(sys.argv) > 2 else None
        for sectors, kind, start, source in parts:
            if source:
                print(f"    pe al doilea dispozitiv, de la {start * SECTOR} la {(start + sectors) * SECTOR}")
                continue
            if kind or (start + sectors) * SECTOR > image:
                sys.exit(f"{name}: extent în afara imaginii")
            if out:
                f.seek(start * SECTOR)
                out.write(f.read(sectors * SECTOR))
