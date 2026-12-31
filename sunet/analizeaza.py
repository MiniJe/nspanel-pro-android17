#!/usr/bin/env python3
"""Măsoară o înregistrare făcută pe panou, canal cu canal. Fără numpy.

    py sunet/analizeaza.py fișier.wav                 niveluri pe canal și pe secundă
    py sunet/analizeaza.py fișier.wav --ton 1000      caută un ton: cât iese din fond
    py sunet/analizeaza.py fișier.wav --trepte        caută pe rând 300 … 8000 Hz

Nivelurile sunt în dBFS (0 = maximul pe care îl poate scrie convertorul). Un canal mort
dă −90 dBFS sau mai jos și nu se mișcă; unul viu urcă atunci când e zgomot în cameră.
Pentru tonuri: fereastră de 100 ms mutată din 50 în 50 ms; „ton” = cea mai tare
fereastră, „fond” = fereastra de la un sfert din clasament, la aceeași frecvență.
Peste 20 dB diferență = tonul s-a auzit pe acel canal.
"""
import math
import struct
import sys
import wave

TREPTE = (300, 500, 1000, 2000, 4000, 8000)
PRAG = 20.0


def db(x):
    return 20 * math.log10(x) if x > 0 else -120.0


def citeste(cale):
    with wave.open(cale, "rb") as w:
        canale, latime, rata, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        brut = w.readframes(n)
    if latime != 2:
        sys.exit(f"aștept 16 biți, fișierul are {latime * 8}")
    n = len(brut) // (2 * canale)
    toate = struct.unpack(f"<{n * canale}h", brut[:n * canale * 2])
    return rata, [toate[c::canale] for c in range(canale)]


def rms(x):
    if not x:
        return 0.0
    m = sum(x) / len(x)
    return math.sqrt(sum((v - m) ** 2 for v in x) / len(x)) / 32768


def goertzel(x, rata, frecventa):
    """Amplitudinea componentei de frecvența dată, raportată la scara întreagă."""
    w = 2 * math.pi * frecventa / rata
    k = 2 * math.cos(w)
    s1 = s2 = 0.0
    for v in x:
        s1, s2 = v + k * s1 - s2, s1
    putere = s1 * s1 + s2 * s2 - k * s1 * s2
    return math.sqrt(max(putere, 0.0)) * 2 / len(x) / 32768


def ferestre(x, rata, frecventa):
    lat, pas = rata // 10, rata // 20
    return [goertzel(x[i:i + lat], rata, frecventa) for i in range(0, len(x) - lat, pas)]


def ton_fond(x, rata, frecventa):
    if frecventa >= rata / 2:
        return None
    f = sorted(ferestre(x, rata, frecventa))
    if not f:
        return None
    return db(f[-1]), db(f[len(f) // 4])


def niveluri(rata, canale):
    secunde = len(canale[0]) // rata
    print(f"{len(canale)} canale, {rata} Hz, {len(canale[0]) / rata:.1f} s")
    print("canal   RMS     vârf   tăiat   pe secunde (RMS, dBFS)")
    for i, x in enumerate(canale):
        varf = max(abs(v) for v in x) / 32768
        taiat = sum(1 for v in x if abs(v) >= 32767)
        pe_sec = " ".join(f"{db(rms(x[s * rata:(s + 1) * rata])):4.0f}" for s in range(secunde))
        stare = "MORT" if varf < 2 / 32768 else ""
        print(f"  {i}   {db(rms(x)):6.1f}  {db(varf):6.1f}  {taiat:5d}   {pe_sec}  {stare}")


def cauta(rata, canale, frecvente):
    auzit = False
    for i, x in enumerate(canale):
        rand = []
        for f in frecvente:
            r = ton_fond(x, rata, f)
            if r is None:
                rand.append(f"{f} Hz: peste jumătatea ratei")
                continue
            ton, fond = r
            ok = ton - fond >= PRAG
            auzit = auzit or ok
            rand.append(f"{f} Hz: {ton:5.1f} dBFS, {ton - fond:4.1f} dB peste fond {'DA' if ok else 'nu'}")
        print(f"  canal {i}: " + " | ".join(rand))
    return auzit


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    arg = sys.argv[1:]
    if not arg:
        sys.exit(__doc__)
    rata, canale = citeste(arg[0])
    niveluri(rata, canale)
    if "--ton" in arg:
        f = int(arg[arg.index("--ton") + 1])
        print(f"Tonul de {f} Hz:")
        sys.exit(0 if cauta(rata, canale, (f,)) else 3)
    if "--trepte" in arg:
        print("Treptele de frecvență:")
        sys.exit(0 if cauta(rata, canale, TREPTE) else 3)


if __name__ == "__main__":
    main()
