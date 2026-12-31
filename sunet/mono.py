#!/usr/bin/env python3
"""Scoate vocea dintr-o înregistrare PDM a panoului: canalele 2 și 3 → un WAV mono.

  py sunet/mono.py mic-pdm.wav voce.wav

Sare peste primele 0,3 s (pocnitura de la deschidere), scoate componenta continuă,
adună cele două microfoane și aduce vârful la -3 dBFS, ca să poată fi ascultată sau
dată unui program de recunoaștere. Tipărește nivelul pe fiecare secundă, înainte de
amplificare: fondul camerei e pe la -75 dBFS, o voce de aproape urcă mult peste.
"""
import math, struct, sys, wave

with wave.open(sys.argv[1], 'rb') as w:
    canale, rata = w.getnchannels(), w.getframerate()
    brut = w.readframes(w.getnframes())
e = struct.unpack('<%dh' % (len(brut) // 2), brut)
a, b = (2, 3) if canale >= 4 else (0, canale - 1)
x = [(e[i + a] + e[i + b]) / 65536.0 for i in range(0, len(e) - canale + 1, canale)]
x = x[int(0.3 * rata):]
medie = sum(x) / max(1, len(x))
x = [v - medie for v in x]
niveluri = []
for s in range(0, len(x), rata):
    buc = x[s:s + rata]
    r = math.sqrt(sum(v * v for v in buc) / len(buc))
    niveluri.append(20 * math.log10(r) if r > 0 else -120.0)
print('nivel pe secunde (dBFS): ' + '  '.join('%.0f' % n for n in niveluri))
print('cea mai tare secundă: %.1f dBFS; cea mai slabă: %.1f dBFS' % (max(niveluri), min(niveluri)))
varf = max(abs(v) for v in x) or 1.0
k = 10 ** (-3 / 20) / varf
with wave.open(sys.argv[2], 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(rata)
    w.writeframes(struct.pack('<%dh' % len(x), *(int(max(-1, min(1, v * k)) * 32767) for v in x)))
