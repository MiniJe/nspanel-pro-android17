#!/usr/bin/env python3
"""Trimite un fișier, octet cu octet, la intrarea unei comenzi de pe panou.

adb_stream.py <serial> <fișier> <comandă>

Vorbește direct cu serverul adb: clientul adb pentru Windows își citește intrarea
în mod text și se oprește la primul octet 0x1A (probat 2026-12-27: 76 KB din 30 MB).
Comanda primește exact mărimea fișierului, prin `head -c`, deci se încheie singură.
"""
import os
import socket
import sys

serial, path, command = sys.argv[1:]
size = os.path.getsize(path)


def request(sock, text):
    sock.sendall(f"{len(text):04x}{text}".encode())
    status = b""
    while len(status) < 4 and (part := sock.recv(4 - len(status))):
        status += part
    if status != b"OKAY":
        sys.exit(f"adb: {text.split(':')[0]}: {status!r} {sock.recv(4096)!r}")


with socket.create_connection(("127.0.0.1", 5037), timeout=60) as s, open(path, "rb") as f:
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    request(s, f"host:transport:{serial}")
    request(s, f"exec:head -c {size} | {command}")
    sent = s.sendfile(f)
    if sent != size:
        sys.exit(f"trimis {sent} din {size}")
    s.settimeout(300)
    while chunk := s.recv(65536):
        sys.stdout.write(chunk.decode(errors="replace"))
