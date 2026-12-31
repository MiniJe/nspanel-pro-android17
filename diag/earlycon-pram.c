// SPDX-License-Identifier: GPL-2.0
/*
 * earlycon=pram,0x<adresa>: consola timpurie într-o zonă persistent_ram (mylan).
 * Zona e cea a consolei din ramoops-ul original (0x130000), deci kernelul din
 * fabrică arată mesajele, după repornire, în /sys/fs/pstore/console-ramoops-0.
 * Prinde opririle dinaintea ramoops-ului propriu. Doar pentru diagnostic.
 */
#include <linux/console.h>
#include <linux/init.h>
#include <linux/io.h>
#include <linux/serial_core.h>
#include <linux/sizes.h>

#define PRAM_SIG	0x43474244
#define PRAM_HEADER	12
#define PRAM_ROOM	(SZ_256K - PRAM_HEADER)

static void __iomem *pram;
static u32 pram_used;

static void pram_write(struct console *con, const char *s, unsigned int n)
{
	while (n-- && pram_used < PRAM_ROOM)
		writeb_relaxed(*s++, pram + PRAM_HEADER + pram_used++);
	writel_relaxed(pram_used, pram + 4);
	writel(pram_used, pram + 8);
}

static int __init pram_setup(struct earlycon_device *device, const char *opt)
{
	if (!device->port.mapbase)
		return -ENODEV;
	pram = early_ioremap(device->port.mapbase, SZ_256K);
	if (!pram)
		return -ENOMEM;
	writel(0, pram + 4);
	writel(0, pram + 8);
	writel(PRAM_SIG, pram);
	device->con->write = pram_write;
	return 0;
}
EARLYCON_DECLARE(pram, pram_setup);
