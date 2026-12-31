#!/usr/bin/env python3
"""Face un anunț pentru difuzorul panoului: semnal de apel, apoi o voce.

  py sunet/apel.py out/sunet/apel-voce.wav out/sunet/apel.wav [VARF_dBFS]

Vocea vine dintr-un fișier WAV de 48 kHz, stereo, 16 biți (sintetizat pe PC, de pildă
cu System.Speech din Windows). Se aduce la vârful cerut (implicit -6 dBFS), iar în față
se pune un semnal din două note, repetat. Începe cu 0,4 s de liniște: codecul pocnește
la pornire și ar mânca prima silabă.
"""
import math, struct, sys, wave

RATA = 48000


def nota(f, durata, tarie):
    n = int(RATA * durata)
    out = []
    for i in range(n):
        t = i / RATA
        # atac scurt, stingere lentă: sună a clopoțel, nu a alarmă
        inf = min(1.0, t / 0.008) * math.exp(-3.5 * t / durata)
        out.append(tarie * inf * (math.sin(2 * math.pi * f * t) + 0.3 * math.sin(4 * math.pi * f * t)))
    return out


def liniste(durata):
    return [0.0] * int(RATA * durata)


def main():
    sursa, dest = sys.argv[1], sys.argv[2]
    varf_db = float(sys.argv[3]) if len(sys.argv) > 3 else -6.0
    with wave.open(sursa, 'rb') as w:
        assert (w.getframerate(), w.getnchannels(), w.getsampwidth()) == (RATA, 2, 2), 'aștept 48 kHz stereo 16 biți'
        brut = w.readframes(w.getnframes())
    e = struct.unpack('<%dh' % (len(brut) // 2), brut)
    voce = [(e[i] + e[i + 1]) / 65536.0 for i in range(0, len(e), 2)]
    varf = max(abs(x) for x in voce) or 1.0
    tinta = 10 ** (varf_db / 20)
    voce = [x * tinta / varf for x in voce]
    t = tinta * 0.6
    if len(sys.argv) > 4 and sys.argv[4] == 'bip':
        # îndemn: întâi vocea, la sfârșit un bip scurt după care se vorbește
        tot = liniste(0.4) + voce + liniste(0.3) + nota(1000, 0.35, t) + liniste(0.1)
    elif len(sys.argv) > 4 and sys.argv[4] == 'simplu':
        tot = liniste(0.4) + voce + liniste(0.3)
    else:
        semnal = nota(784, 0.35, t) + nota(1047, 0.55, t) + liniste(0.25) + nota(784, 0.35, t) + nota(1047, 0.55, t)
        tot = liniste(0.4) + semnal + liniste(0.5) + voce + liniste(0.5)
    with wave.open(dest, 'wb') as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATA)
        w.writeframes(b''.join(struct.pack('<hh', v, v) for v in (int(max(-1, min(1, x)) * 32767) for x in tot)))
    print('%s: %.1f s, vârf %.1f dBFS' % (dest, len(tot) / RATA, varf_db))


if __name__ == '__main__':
    main()
