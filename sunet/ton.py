#!/usr/bin/env python3
"""Face fișierele de probă pentru difuzor, pe PC, în out/sunet/.

    py sunet/ton.py [nivel_dBFS]      implicit -24 (difuzorul e reglat la maximum în mixer)

ton-1k.wav   1 s liniște, 3 s ton de 1 kHz, 1 s liniște
trepte.wav   1 s liniște, apoi 300, 500, 1000, 2000, 4000, 8000 Hz, câte 0,6 s, cu pauze

48 kHz, stereo, 16 biți: ce primește codecul RK817 fără conversie.
"""
import math
import os
import struct
import sys
import wave

RATA = 48000
TREPTE = (300, 500, 1000, 2000, 4000, 8000)


def ton(frecventa, secunde, amplitudine):
    n = int(RATA * secunde)
    rampa = int(RATA * 0.02)
    out = []
    for i in range(n):
        castig = min(1.0, i / rampa, (n - 1 - i) / rampa)
        out.append(int(32767 * amplitudine * castig * math.sin(2 * math.pi * frecventa * i / RATA)))
    return out


def liniste(secunde):
    return [0] * int(RATA * secunde)


def scrie(cale, esantioane):
    with wave.open(cale, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATA)
        w.writeframes(b"".join(struct.pack("<hh", e, e) for e in esantioane))
    print(f"{cale}: {len(esantioane) / RATA:.1f} s")


def main():
    nivel = float(sys.argv[1]) if len(sys.argv) > 1 else -24.0
    a = 10 ** (nivel / 20)
    dosar = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "out", "sunet")
    os.makedirs(dosar, exist_ok=True)
    scrie(os.path.join(dosar, "ton-1k.wav"), liniste(1) + ton(1000, 3, a) + liniste(1))
    trepte = liniste(1)
    for f in TREPTE:
        trepte += ton(f, 0.6, a) + liniste(0.2)
    scrie(os.path.join(dosar, "trepte.wav"), trepte + liniste(0.8))
    print(f"nivel: {nivel:.0f} dBFS")


if __name__ == "__main__":
    main()
