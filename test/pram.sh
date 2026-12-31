#!/bin/bash
# Pornește kernelul de diagnostic în QEMU și scoate din memorie jurnalul lui.
cd /tmp
(sleep 25; echo 'pmemsave 0x7ff00000 0x40000 "/tmp/pram.bin"'; sleep 2; echo quit) |
	timeout 60 qemu-system-aarch64 -M virt,virtualization=on,gic-version=2 -cpu cortex-a35 -m 1024 -smp 4 \
	-display none -serial null -monitor stdio -kernel /p/out/a17-diag-Image \
	-append "earlycon=pram,0x7ff00000 ignore_loglevel mem=960M panic=0" 2>&1 | tail -3
python3 -c '
import struct
d=open("/tmp/pram.bin","rb").read(); s,a,b=struct.unpack_from("<III",d)
print(hex(s),a,b); t=d[12:12+b].decode(errors="replace"); print(t[:400]); print("..."); print(t[-600:])'
