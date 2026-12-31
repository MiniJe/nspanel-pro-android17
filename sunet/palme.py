#!/usr/bin/env python3
"""Numără bătăile din palme dintr-o înregistrare PDM a panoului (canalele 2 și 3).

  py sunet/palme.py raspuns-...-pdm.wav      tipărește momentele și, pe ultima linie, numărul

O bătaie = un salt brusc de energie: fereastră de 10 ms cu cel puțin 25 dB peste fondul
înregistrării și cu cel puțin 12 dB peste ce era cu 30 ms înainte; după fiecare, 120 ms
în care nu se mai numără (ecoul camerei). Primele 0,3 s se sar (pocnitura de la deschidere).
"""
import math, struct, sys, wave

with wave.open(sys.argv[1], 'rb') as w:
    c, r = w.getnchannels(), w.getframerate()
    b = w.readframes(w.getnframes())
e = struct.unpack('<%dh' % (len(b) // 2), b)
x = [(e[i + 2] + e[i + 3]) / 65536.0 for i in range(0, len(e) - c + 1, c)][int(0.3 * r):]
# trece-sus simplu: bătaia din palme e sus în spectru, vocea și zumzetul jos
y = [x[i] - x[i - 1] for i in range(1, len(x))]
n = r // 100
niv = []
for s in range(0, len(y) - n, n):
    buc = y[s:s + n]
    rm = math.sqrt(sum(v * v for v in buc) / n)
    niv.append(20 * math.log10(rm) if rm > 0 else -120.0)
fond = sorted(niv)[len(niv) // 4]
batai, ultima = [], -100
for i in range(3, len(niv)):
    if niv[i] > fond + 25 and niv[i] > niv[i - 3] + 12 and i - ultima >= 12:
        batai.append(i)
        ultima = i
for i in batai:
    print('  %.2f s  %.0f dBFS' % (0.3 + i / 100, niv[i]))
print('fond %.0f dBFS' % fond)
print(len(batai))
