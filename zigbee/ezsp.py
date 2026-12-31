#!/usr/bin/env python3
"""Probe pentru radioul Zigbee al panoului (EFR32MG21 pe /dev/ttyS5), fără nimic instalat.

    py zigbee/ezsp.py stare             radioul răspunde? versiuni, adresă, configurare
    py zigbee/ezsp.py ecou [N]          N cadre de ecou pe legătura serială (implicit 200)
    py zigbee/ezsp.py energie [TRECERI] zgomotul pe canalele 11–26 (implicit 3 treceri)
    py zigbee/ezsp.py retele            rețelele Zigbee care se aud din locul panoului
    py zigbee/ezsp.py tot               cele patru de mai sus, pe rând
    py zigbee/ezsp.py memorie           radioul ține minte o rețea (de la eWeLink)?
    py zigbee/ezsp.py retea [SECUNDE]   rețea de probă: poarta deschisă SECUNDE (implicit
                                        120), arată cine intră, apoi rețeaua e desființată

Primele cinci nu schimbă nimic în radio: nu formează o rețea și nu scriu în memoria lui.
`retele` emite cereri de baliză (ca orice dispozitiv care caută o rețea). `memorie`
pornește stiva cu ce are salvat, deci dacă există o rețea veche, radioul o reia ca
coordonator până la următoarea rulare. La început radioul e repornit prin cadrul ASH RST.

`retea` SCRIE în memoria radioului: formează o rețea nouă (canalul din CANAL, implicit
20; PAN și cheie la întâmplare), iar la sfârșit o părăsește. Refuză dacă radioul ține
minte altă rețea, în afară de cazul FORTEAZA=1. Un dispozitiv împerecheat aici iese din
rețeaua lui de acum (Zigbee2MQTT) și trebuie împerecheat din nou acolo.

Panoul: NSPANEL_SERIAL din config.env (sau din mediu), prin serverul adb de pe PC.
Pe panou rulează doar `stty` și două `cat`, ca root; se opresc la închiderea legăturii.

Protocolul: EZSP (versiunea raportată de radio, 8 la firmware-ul din fabrică) peste
ASH (UG101). `-v` arată cadrele brute.
"""
import os
import socket
import struct
import subprocess
import sys
import time


def _panou():
    """Seria panoului: din mediu sau din config.env, ca la scripturile .sh."""
    s = os.environ.get("NSPANEL_SERIAL", "")
    cale = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "config.env")
    if not s and os.path.exists(cale):
        for linie in open(cale, encoding="utf-8"):
            if linie.strip().startswith("NSPANEL_SERIAL="):
                s = linie.split("=", 1)[1].strip().strip("'\"")
    if not s:
        sys.exit("NSPANEL_SERIAL lipsește: completează config.env (vezi config.example.env)")
    return s


PANOU = _panou()
TTY = "/dev/ttyS5"
VERBOSE = "-v" in sys.argv

FLAG, ESC, XON, XOFF, SUB, CAN = 0x7E, 0x7D, 0x11, 0x13, 0x18, 0x1A
REZERVATE = {FLAG, ESC, XON, XOFF, SUB, CAN}


def crc(data):
    c = 0xFFFF
    for b in data:
        c ^= b << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) if c & 0x8000 else c << 1
            c &= 0xFFFF
    return c


def amesteca(data):
    """Secvența pseudo-aleatoare ASH; aceeași funcție la trimitere și la primire."""
    r, out = 0x42, bytearray()
    for b in data:
        out.append(b ^ r)
        r = (r >> 1) ^ 0xB8 if r & 1 else r >> 1
    return bytes(out)


def cadru(control, data=b""):
    corp = bytes([control]) + data
    corp += struct.pack(">H", crc(corp))
    out = bytearray()
    for b in corp:
        if b in REZERVATE:
            out += bytes([ESC, b ^ 0x20])
        else:
            out.append(b)
    out.append(FLAG)
    return bytes(out)


assert cadru(0xC0) == bytes.fromhex("c038bc7e"), "CRC ASH greșit"


class Eroare(Exception):
    pass


class Radio:
    def __init__(self, serial):
        if ":" in serial:
            subprocess.run(["adb", "connect", serial], capture_output=True, timeout=20)
        self.s = socket.create_connection(("127.0.0.1", 5037), timeout=10)
        self.s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self._cere(f"host:transport:{serial}")
        # Un singur cititor pe port: îl oprim pe cel rămas de la o rulare întreruptă.
        self._cere(
            "exec:su 0 sh -c '"
            f'pkill -x -f "cat {TTY}"; '
            f"stty -F {TTY} 115200 raw -echo -ixon -ixoff -crtscts 2>/dev/null || stty -F {TTY} 115200 raw -echo; "
            f"cat {TTY} & R=$!; cat > {TTY}; kill $R'"
        )
        self.buf = bytearray()
        self.rx_urm = 0      # numărul cadrului pe care îl aștept de la radio
        self.tx_urm = 0      # numărul următorului meu cadru
        self.seq = 0
        self.ext = False     # format EZSP extins (versiunea 8 și peste)
        self.coada = []      # cadre EZSP primite și încă necitite
        self.retrimise = 0
        self.crc_gresit = 0

    def _cere(self, text):
        self.s.sendall(f"{len(text):04x}{text}".encode())
        r = b""
        while len(r) < 4:
            p = self.s.recv(4 - len(r))
            if not p:
                break
            r += p
        if r != b"OKAY":
            raise Eroare(f"adb: {text.split(':')[0]}: {r!r} {self.s.recv(300)!r}")

    def inchide(self):
        try:
            self.s.shutdown(socket.SHUT_WR)
            self.s.settimeout(2)
            while self.s.recv(4096):
                pass
        except OSError:
            pass
        self.s.close()

    # --- ASH -------------------------------------------------------------
    def _scrie(self, octeti, ce):
        if VERBOSE:
            print(f"   > {ce:5} {octeti.hex()}")
        self.s.sendall(octeti)

    def _cadru_brut(self, limita):
        """Următorul cadru ASH întreg (fără umplutură, cu CRC verificat) sau None."""
        while True:
            while FLAG in self.buf:
                i = self.buf.index(FLAG)
                brut, self.buf = self.buf[:i], self.buf[i + 1:]
                if CAN in brut:                      # anulare: ce era înainte nu contează
                    brut = brut[len(brut) - brut[::-1].index(CAN):]
                if SUB in brut or not brut:
                    continue
                out, esc = bytearray(), False
                for b in brut:
                    if b in (XON, XOFF):
                        continue
                    if esc:
                        out.append(b ^ 0x20)
                        esc = False
                    elif b == ESC:
                        esc = True
                    else:
                        out.append(b)
                if len(out) < 3 or crc(out[:-2]) != struct.unpack(">H", out[-2:])[0]:
                    self.crc_gresit += 1
                    if VERBOSE:
                        print(f"   < CRC greșit {bytes(out).hex()}")
                    continue
                if VERBOSE:
                    print(f"   <       {bytes(out).hex()}")
                return bytes(out[:-2])
            rest = limita - time.monotonic()
            if rest <= 0:
                return None
            self.s.settimeout(rest)
            try:
                p = self.s.recv(4096)
            except socket.timeout:
                return None
            if not p:
                raise Eroare("legătura cu panoul s-a închis")
            self.buf += p

    def _primeste(self, limita):
        """Citește până la limită; cadrele DATA merg în coadă. Întoarce ultimul ACK văzut."""
        ack = None
        while True:
            f = self._cadru_brut(limita)
            if f is None:
                return ack
            c = f[0]
            if c & 0x80 == 0:                        # DATA
                nr, ack = (c >> 4) & 7, c & 7
                if nr == self.rx_urm:
                    self.rx_urm = (self.rx_urm + 1) & 7
                    self.coada.append(amesteca(f[1:]))
                self._scrie(cadru(0x80 | self.rx_urm), "ACK")
                return ack
            if c & 0xE0 == 0x80:                     # ACK
                ack = c & 7
                return ack
            if c & 0xE0 == 0xA0:                     # NAK
                return -1
            if c == 0xC2:
                raise Eroare(f"radioul a raportat eroare ASH, cod 0x{f[2]:02x}")
            if c == 0xC1:
                raise Eroare("radioul a repornit singur (RSTACK neașteptat)")

    def reset(self):
        self._scrie(bytes([CAN]) + cadru(0xC0), "RST")
        limita = time.monotonic() + 5
        while (f := self._cadru_brut(limita)) is not None:
            if f[0] == 0xC1:
                self.rx_urm = self.tx_urm = 0
                self.coada.clear()
                return f[1], f[2]                    # versiunea ASH, motivul repornirii
        raise Eroare("radioul nu a răspuns la RST în 5 s")

    def _trimite(self, date):
        nr = self.tx_urm
        self.tx_urm = (nr + 1) & 7
        for incercare in range(4):
            control = (nr << 4) | (0x08 if incercare else 0) | self.rx_urm
            self._scrie(cadru(control, amesteca(date)), "DATA")
            limita = time.monotonic() + 1.6
            while time.monotonic() < limita:
                ack = self._primeste(limita)
                if ack == self.tx_urm:
                    return
                if ack == -1:
                    break
            self.retrimise += 1
        raise Eroare("radioul nu a confirmat cadrul după patru încercări")

    # --- EZSP ------------------------------------------------------------
    def _desparte(self, f):
        """(id cadru, parametri) dintr-un cadru EZSP primit."""
        if self.ext:
            return struct.unpack_from("<H", f, 3)[0], f[5:]
        if f[2] == 0xFF:
            return f[4], f[5:]
        return f[2], f[3:]

    def comanda(self, ident, param=b"", asteptare=3.0):
        self.seq = (self.seq + 1) & 0xFF
        if self.ext:
            antet = bytes([self.seq, 0x00, 0x01]) + struct.pack("<H", ident)
        else:
            antet = bytes([self.seq, 0x00, ident])
        self._trimite(antet + param)
        limita = time.monotonic() + asteptare
        while True:
            for i, f in enumerate(self.coada):
                if f[0] == self.seq and self._desparte(f)[0] == ident:
                    del self.coada[i]
                    return self._desparte(f)[1]
            if time.monotonic() >= limita:
                raise Eroare(f"fără răspuns la comanda 0x{ident:04x}")
            self._primeste(limita)

    def anunt(self, asteptare):
        """Următorul cadru venit de la radio fără să fie răspunsul unei comenzi."""
        limita = time.monotonic() + asteptare
        while not self.coada:
            if time.monotonic() >= limita:
                return None
            self._primeste(limita)
        return self._desparte(self.coada.pop(0))

    def porneste(self):
        ash, motiv = self.reset()
        # Prima comandă pleacă în formatul vechi; răspunsul vine în formatul radioului.
        self.seq = 1
        self._trimite(bytes([self.seq, 0x00, 0x00, 0x04]))
        limita = time.monotonic() + 3
        while not self.coada:
            if time.monotonic() >= limita:
                raise Eroare("fără răspuns la comanda de versiune")
            self._primeste(limita)
        f = self.coada.pop(0)
        r = f[5:] if f[2] in (0xFF, 0x01) and len(f) >= 9 else f[3:]
        ver = r[0]
        if ver >= 8:
            self.ext = True
            r = self.comanda(0x0000, bytes([ver]))
        tip, stiva = r[1], struct.unpack_from("<H", r, 2)[0]
        return {"ash": ash, "motiv": motiv, "ezsp": r[0], "tip": tip,
                "stiva": f"{stiva >> 12}.{(stiva >> 8) & 15}.{(stiva >> 4) & 15}.{stiva & 15}"}


MOTIVE = {0x00: "necunoscut", 0x01: "extern", 0x02: "pornire la alimentare", 0x03: "watchdog",
          0x06: "eroare internă", 0x09: "bootloader", 0x0B: "software"}
STARI = {0: "fără rețea (stiva oprită)", 1: "se alătură unei rețele", 2: "în rețea",
         3: "în rețea, fără părinte", 4: "părăsește rețeaua"}
CONFIG = {0x01: "tampoane de pachete", 0x02: "tabela de vecini", 0x05: "tabela de adrese",
          0x07: "tabela de rute", 0x0C: "profilul stivei", 0x0D: "nivelul de securitate",
          0x11: "copii (dispozitive finale) cel mult", 0x1A: "tabela de rute sursă"}


def mhz(canal):
    return 2405 + 5 * (canal - 11)


def proba_stare(r, info):
    print(f"Radioul răspunde: ASH v{info['ash']}, repornire: {MOTIVE.get(info['motiv'], hex(info['motiv']))}")
    print(f"EZSP {info['ezsp']}, stiva EmberZNet {info['stiva']} (tip {info['tip']})")
    v = r.comanda(0x00AA, b"\x11")
    if v[0] == 0 and v[1] >= 7:
        build, major, minor, patch, special, tip = struct.unpack_from("<HBBBBB", v, 2)
        print(f"Versiunea completă: {major}.{minor}.{patch}.{special} build {build}")
    eui = r.comanda(0x0026)[:8][::-1]
    arata = eui.hex(":") if "--eui" in sys.argv else eui[:3].hex(":") + ":…  (întreagă cu --eui)"
    print(f"Adresa IEEE: {arata}")
    for nr, nume in ((0x01, "producător"), (0x02, "placă")):
        t = r.comanda(0x000B, bytes([nr]))
        text = bytes(b for b in t[1:1 + t[0]] if 32 <= b < 127).decode()
        print(f"Jeton de fabrică, {nume}: {text or '(gol)'}")
    t = r.comanda(0x000B, b"\x03")
    print(f"Cod de producător: 0x{struct.unpack_from('<H', t, 1)[0]:04x}")
    x = r.comanda(0x0013)
    if x[0] == 0:
        print(f"Extensie de producător (XNCP): 0x{struct.unpack_from('<H', x, 1)[0]:04x}, versiunea {struct.unpack_from('<H', x, 3)[0]}")
    else:
        print("Extensie de producător (XNCP): nu are")
    st = r.comanda(0x0018)[0]
    print(f"Starea rețelei: {STARI.get(st, st)}")
    print("Configurarea stivei:")
    for ident, nume in CONFIG.items():
        c = r.comanda(0x0052, bytes([ident]))
        print(f"  {nume}: {struct.unpack_from('<H', c, 1)[0] if c[0] == 0 else 'necunoscut'}")


def proba_ecou(r, n=200):
    timpi, gresite = [], 0
    for i in range(n):
        date = os.urandom(64)
        t0 = time.monotonic()
        raspuns = r.comanda(0x0081, bytes([len(date)]) + date)
        timpi.append((time.monotonic() - t0) * 1000)
        if raspuns[1:1 + raspuns[0]] != date:
            gresite += 1
    timpi.sort()
    print(f"Ecou: {n} cadre de 64 de octeți, {gresite} întoarse greșit, "
          f"{r.retrimise} retrimise, {r.crc_gresit} cu CRC greșit")
    print(f"Durata unui dus-întors (prin adb și Wi-Fi): mediană {timpi[n // 2]:.0f} ms, "
          f"cel mai lent {timpi[-1]:.0f} ms")
    return gresite == 0


def proba_energie(r, treceri=3, durata=5):
    """Energia pe fiecare canal: cea mai mare valoare văzută în fereastra de ascultare."""
    valori = {c: [] for c in range(11, 27)}
    per_canal = (2 ** durata + 1) * 0.01536
    for _ in range(treceri):
        st = r.comanda(0x001A, struct.pack("<BIB", 0, 0x07FFF800, durata))[0]
        if st != 0:
            raise Eroare(f"radioul a refuzat scanarea de energie, cod 0x{st:02x}")
        limita = time.monotonic() + 16 * per_canal + 5
        while True:
            a = r.anunt(limita - time.monotonic())
            if a is None:
                raise Eroare("scanarea de energie nu s-a încheiat")
            ident, p = a
            if ident == 0x0048:
                valori[p[0]].append(struct.unpack_from("<b", p, 1)[0])
            elif ident == 0x001C:
                break
    print(f"Energie pe canale ({treceri} treceri, {per_canal * 1000:.0f} ms pe canal; vârful văzut, în dBm):")
    for c, v in valori.items():
        if not v:
            print(f"  canal {c}  {mhz(c)} MHz  fără valoare")
            continue
        maxim = max(v)
        bara = "#" * max(0, (maxim + 100) // 2)
        print(f"  canal {c}  {mhz(c)} MHz  {maxim:4d}  (minim {min(v):4d})  {bara}")
    print("  Wi-Fi 2,4 GHz: canalul 1 acoperă Zigbee 11–14, canalul 6 acoperă 16–19, canalul 11 acoperă 21–24.")
    return valori


def proba_retele(r, durata=4):
    st = r.comanda(0x001A, struct.pack("<BIB", 1, 0x07FFF800, durata))[0]
    if st != 0:
        raise Eroare(f"radioul a refuzat căutarea de rețele, cod 0x{st:02x}")
    gasite = {}
    limita = time.monotonic() + 16 * (2 ** durata + 1) * 0.01536 + 8
    while True:
        a = r.anunt(limita - time.monotonic())
        if a is None:
            raise Eroare("căutarea de rețele nu s-a încheiat")
        ident, p = a
        if ident == 0x001B:
            canal, pan = struct.unpack_from("<BH", p, 0)
            ext = p[3:11][::-1].hex(":")
            permite, profil, _upd, lqi, rssi = struct.unpack_from("<BBBBb", p, 11)
            vechi = gasite.get((canal, pan))
            if vechi is None or rssi > vechi[4]:
                gasite[(canal, pan)] = (ext, permite, profil, lqi, rssi)
        elif ident == 0x001C:
            break
    print(f"Rețele Zigbee auzite: {len(gasite)}")
    for (canal, pan), (ext, permite, profil, lqi, rssi) in sorted(gasite.items()):
        print(f"  canal {canal}  PAN 0x{pan:04x}  {ext}  semnal {rssi} dBm, calitate {lqi}/255, "
              f"{'primește' if permite else 'nu primește'} dispozitive noi, profil {profil}")
    return gasite


def proba_memorie(r):
    """Pornește stiva cu rețeaua salvată, dacă există. Întoarce parametrii ei sau None."""
    st = r.comanda(0x0017, b"\x00\x00")[0]
    if st == 0x93:
        print("Radioul nu ține minte nicio rețea (răspuns: nu e în rețea).")
        return None
    if st != 0:
        print(f"Pornirea stivei a dat codul 0x{st:02x}; nu pot spune dacă există o rețea salvată.")
        return None
    limita = time.monotonic() + 10
    while (a := r.anunt(limita - time.monotonic())) is not None:
        if a[0] == 0x0019:
            break
    par = parametri(r)
    print("Radioul ține minte o rețea și a reluat-o:")
    arata_parametri(par)
    return par


def parametri(r):
    p = r.comanda(0x0028)
    if p[0] != 0:
        return None
    ext = p[2:10][::-1].hex(":")
    pan, putere, canal = struct.unpack_from("<HbB", p, 10)
    return {"tip": p[1], "ext": ext, "pan": pan, "putere": putere, "canal": canal}


TIPURI = {1: "coordonator", 2: "router", 3: "dispozitiv final", 4: "dispozitiv final adormit"}
INTRARI = {0: "reintrare securizată", 1: "intrare nouă", 2: "a plecat", 3: "reintrare nesecurizată"}


def arata_parametri(par):
    print(f"  rol: {TIPURI.get(par['tip'], par['tip'])}, canal {par['canal']}, PAN 0x{par['pan']:04x}, "
          f"PAN extins {par['ext']}, putere {par['putere']} dBm")


def verifica(r, ce, st):
    if st != 0:
        raise Eroare(f"{ce}: radioul a răspuns cu codul 0x{st:02x}")


def proba_retea(r, secunde=120):
    canal = int(os.environ.get("CANAL", "20"))
    veche = proba_memorie(r)
    if veche is not None and os.environ.get("FORTEAZA") != "1":
        print("Nu formez o rețea nouă peste cea salvată. Cu FORTEAZA=1 o înlocuiesc.")
        return False
    if veche is not None:
        verifica(r, "părăsirea rețelei vechi", r.comanda(0x0020)[0])
        time.sleep(2)
    r.porneste()                                     # stivă curată, apoi configurare
    verifica(r, "profilul stivei", r.comanda(0x0053, struct.pack("<BH", 0x0C, 2))[0])
    verifica(r, "nivelul de securitate", r.comanda(0x0053, struct.pack("<BH", 0x0D, 5))[0])
    # Cheia de legătură cunoscută de toate dispozitivele Zigbee 3.0, cheie de rețea nouă.
    stare = struct.pack("<H", 0x0100 | 0x0200 | 0x0004 | 0x0800) + b"ZigBeeAlliance09" \
        + os.urandom(16) + b"\x00" + bytes(8)
    verifica(r, "starea de securitate", r.comanda(0x0068, stare)[0])
    pan = struct.unpack("<H", os.urandom(2))[0] & 0x3FFF or 0x1A2B
    retea = os.urandom(8) + struct.pack("<HbBBHBI", pan, 8, canal, 0, 0, 0, 1 << canal)
    verifica(r, "formarea rețelei", r.comanda(0x001E, retea)[0])
    limita = time.monotonic() + 15
    sus = False
    while (a := r.anunt(limita - time.monotonic())) is not None:
        if a[0] == 0x0019:
            sus = a[1][0] == 0x90
            break
    if not sus:
        raise Eroare("rețeaua nu a pornit în 15 s")
    par = parametri(r)
    print("Rețeaua de probă a pornit:")
    arata_parametri(par)
    try:
        verifica(r, "politica de primire", r.comanda(0x0055, bytes([0x00, 0x03]))[0])
        r.comanda(0x0055, bytes([0x05, 0x51]))       # dă cheia de legătură celor care o cer
        durata = min(secunde, 254)
        verifica(r, "deschiderea porții", r.comanda(0x0022, bytes([durata]))[0])
        print(f"Poarta e deschisă {durata} s: pune acum dispozitivul în modul de împerechere.")
        intrati = {}
        limita = time.monotonic() + durata
        while time.monotonic() < limita:
            a = r.anunt(limita - time.monotonic())
            if a is None:
                break
            ident, p = a
            if ident == 0x0024:                      # trustCenterJoinHandler
                nod = struct.unpack_from("<H", p, 0)[0]
                eui = p[2:10][::-1].hex(":")
                print(f"  {time.strftime('%H:%M:%S')}  {INTRARI.get(p[10], p[10])}: {eui}, adresă 0x{nod:04x}")
                intrati[eui] = p[10]
            elif ident == 0x0023:                    # childJoinHandler
                print(f"  {time.strftime('%H:%M:%S')}  copil {'intrat' if p[1] else 'plecat'}: "
                      f"{p[4:12][::-1].hex(':')}, tip {TIPURI.get(p[12], p[12])}")
            elif ident == 0x0045:                    # incomingMessageHandler
                profil, cluster = struct.unpack_from("<HH", p, 1)
                lqi, rssi, sursa = p[12], struct.unpack_from("<b", p, 13)[0], struct.unpack_from("<H", p, 14)[0]
                print(f"  {time.strftime('%H:%M:%S')}  mesaj de la 0x{sursa:04x}: profil 0x{profil:04x}, "
                      f"cluster 0x{cluster:04x}, semnal {rssi} dBm, calitate {lqi}/255")
        print(f"Dispozitive văzute la poartă: {len(intrati)}")
    finally:
        r.comanda(0x0022, b"\x00")
        st = r.comanda(0x0020)[0]
        limita = time.monotonic() + 10
        while (a := r.anunt(limita - time.monotonic())) is not None:
            if a[0] == 0x0019 and a[1][0] == 0x91:
                break
        stare = r.comanda(0x0018)[0]
        print(f"Rețeaua de probă a fost părăsită (cod 0x{st:02x}); starea radioului: {STARI.get(stare, stare)}")
    return True


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    arg = [a for a in sys.argv[1:] if not a.startswith("-")]
    proba = arg[0] if arg else "stare"
    numar = int(arg[1]) if len(arg) > 1 else None
    r = Radio(PANOU)
    try:
        info = r.porneste()
        if proba in ("stare", "tot"):
            proba_stare(r, info)
        else:
            print(f"Radioul răspunde: EZSP {info['ezsp']}, stiva {info['stiva']}")
        if proba in ("ecou", "tot"):
            proba_ecou(r, numar or 200)
        if proba in ("energie", "tot"):
            proba_energie(r, numar or 3)
        if proba in ("retele", "tot"):
            proba_retele(r)
        if proba == "memorie":
            proba_memorie(r)
        if proba == "retea":
            proba_retea(r, numar or 120)
        if proba not in ("stare", "ecou", "energie", "retele", "tot", "memorie", "retea"):
            sys.exit(__doc__)
    except Eroare as e:
        print(f"EȘEC: {e}")
        sys.exit(2)
    finally:
        r.inchide()


if __name__ == "__main__":
    main()
