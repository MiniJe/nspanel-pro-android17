#!/usr/bin/env python3
"""Dezarhivează dmesg-ramoops-0.enc.z, jurnalul de după o eroare fatală.

citeste-jurnal.py <fișier> [ieșire.txt]

Kernelul 6.18 îl scrie cu „deflate” simplu, pe care cel din Android 8.1 nu știe
să îl citească; fișierul de pe panou e totuși întreg. Primele rânduri lipsesc
când jurnalul nu încape.
"""
import sys
import zlib

raw = open(sys.argv[1], "rb").read()
try:
    text = zlib.decompressobj(-15).decompress(raw)
except zlib.error:
    text = raw
if len(sys.argv) > 2:
    open(sys.argv[2], "wb").write(text)
else:
    sys.stdout.buffer.write(text)
