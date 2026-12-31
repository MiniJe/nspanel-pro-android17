/*
 * Păstrează memoria panoului datele pe care nu le atinge nimeni?
 *   pastrare <MB> <secunde de așteptare> <runde> [bit de stricat, pentru probă]
 * Umple memoria (runde perechi: date aleatoare; impare: inversul lor), o lasă
 * neatinsă, apoi o verifică și scrie fiecare diferență, cu adresa fizică.
 */
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

static uint64_t mix(uint64_t x)
{
	x ^= x >> 30; x *= 0xbf58476d1ce4e5b9ull;
	x ^= x >> 27; x *= 0x94d049bb133111ebull;
	return x ^ x >> 31;
}

static uint64_t phys(void *p)
{
	uint64_t e = 0, page = sysconf(_SC_PAGESIZE);
	int fd = open("/proc/self/pagemap", O_RDONLY);
	if (fd < 0)
		return 0;
	if (pread(fd, &e, 8, (uintptr_t)p / page * 8) != 8)
		e = 0;
	close(fd);
	return (e & ((1ull << 55) - 1)) * page + (uintptr_t)p % page;
}

int main(int argc, char **argv)
{
	if (argc < 4)
		return 2;
	size_t words = strtoul(argv[1], 0, 10) << 17;
	int wait = atoi(argv[2]), rounds = atoi(argv[3]);
	unsigned long total = 0;
	uint64_t *m = mmap(NULL, words * 8, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);

	setvbuf(stdout, NULL, _IOLBF, 0);
	if (m == MAP_FAILED)
		return 2;
	if (mlock(m, words * 8)) {
		perror("mlock");
		return 2;
	}
	for (int r = 0; r < rounds; r++) {
		uint64_t inv = r & 1 ? ~0ull : 0, seed = (uint64_t)(r / 2 + 1) << 40;
		unsigned long bad = 0;
		for (size_t i = 0; i < words; i++)
			m[i] = mix(seed + i + 1) ^ inv;
		__sync_synchronize();
		if (argc > 4 && r == rounds - 1)
			m[words / 3] ^= 1ull << atoi(argv[4]);
		sleep(wait);
		for (size_t i = 0; i < words; i++) {
			uint64_t got = ((volatile uint64_t *)m)[i], want = mix(seed + i + 1) ^ inv;
			if (got != want) {
				uint64_t again = ((volatile uint64_t *)m)[i];
				if (bad++ < 50)
					printf("BIT SCHIMBAT runda %d fizic 0x%llx citit %016llx din nou %016llx corect %016llx diferenta %016llx\n",
					       r + 1, (unsigned long long)phys(&m[i]), (unsigned long long)got, (unsigned long long)again,
					       (unsigned long long)want, (unsigned long long)(got ^ want));
			}
		}
		total += bad;
		printf("PASTRARE runda %d din %d, %s MB, %d s: diferente %lu\n", r + 1, rounds, argv[1], wait, bad);
	}
	printf("PASTRARE gata: diferente %lu\n", total);
	return total ? 1 : 0;
}
