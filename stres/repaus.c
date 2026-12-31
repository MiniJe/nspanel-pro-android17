/*
 * Trece nucleele panoului de cât mai multe ori prin repaus și trezire.
 *   repaus <secunde> [min_us max_us]     implicit 1000 3500
 * Câte un fir pe nucleu. Jumătate din timp firele se trezesc toate în aceeași
 * clipă (ca la căderea din 2026-12-28, 04:52), jumătate la întâmplare. După
 * fiecare trezire verifică 64 KiB scriși înainte. Numără trezirile și erorile.
 */
#define _GNU_SOURCE
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define WORDS 8192
static uint64_t start_ns, end_ns, lo = 1000, hi = 3500;
static volatile uint64_t wakes[64], errors[64];

static uint64_t now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000000000ull + t.tv_nsec;
}

static uint64_t mix(uint64_t x)
{
	x ^= x >> 30; x *= 0xbf58476d1ce4e5b9ull;
	x ^= x >> 27; x *= 0x94d049bb133111ebull;
	return x ^ x >> 31;
}

static void *run(void *arg)
{
	long cpu = (long)arg;
	cpu_set_t set;
	uint64_t *buf = aligned_alloc(64, WORDS * 8), n = 0, slot = 0, next = start_ns;

	CPU_ZERO(&set);
	CPU_SET(cpu, &set);
	if (!buf || sched_setaffinity(0, sizeof(set), &set))
		exit(2);
	while (now() < end_ns) {
		int together = ((now() - start_ns) / 5000000000ull) % 2 == 0;
		uint64_t t = now(), seed = mix(cpu << 48 ^ n);

		/* scrie câte 512 octeți, verifică tot doar din când în când */
		for (int i = 0; i < 64; i++)
			buf[(n * 64 + i) % WORDS] = mix(seed + i);
		if (together) {
			/* aceleași clipe pe toate nucleele, calculate din număr */
			while (next <= t + 200000) {
				next += (lo + mix(++slot) % (hi - lo + 1)) * 1000;
			}
		} else {
			next = t + (lo + mix(seed) % (hi - lo + 1)) * 1000;
		}
		struct timespec ts = { next / 1000000000ull, next % 1000000000ull };
		clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &ts, NULL);
		for (int i = 0; i < 64; i++)
			if (buf[(n * 64 + i) % WORDS] != mix(seed + i))
				errors[cpu]++;
		n++;
		wakes[cpu] = n;
		if (!together) {
			/* la reluare, firele pornesc iar din același punct */
			uint64_t period = (now() - start_ns) / 5000000000ull + 1;
			next = start_ns + period * 5000000000ull;
			slot = period << 20;
		}
	}
	return NULL;
}

int main(int argc, char **argv)
{
	int cpus = sysconf(_SC_NPROCESSORS_ONLN), secs = argc > 1 ? atoi(argv[1]) : 10;
	pthread_t th[64];
	uint64_t w = 0, e = 0;

	if (argc > 3) {
		lo = atoi(argv[2]);
		hi = atoi(argv[3]);
	}
	if (cpus > 64 || secs < 1 || hi < lo)
		return 2;
	start_ns = now();
	end_ns = start_ns + secs * 1000000000ull;
	for (long i = 0; i < cpus; i++)
		if (pthread_create(&th[i], NULL, run, (void *)i))
			return 2;
	for (int i = 0; i < cpus; i++)
		pthread_join(th[i], NULL);
	for (int i = 0; i < cpus; i++) {
		w += wakes[i];
		e += errors[i];
	}
	printf("REPAUS nuclee %d, treziri %llu (%llu/s), erori %llu\n", cpus, (unsigned long long)w,
	       (unsigned long long)w / secs, (unsigned long long)e);
	return e ? 1 : 0;
}
