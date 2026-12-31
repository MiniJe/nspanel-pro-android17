# How it works

## The idea

The install described by the base project rewrites the partition table and `boot`.
WallView lost a panel because the factory U-Boot hangs on a mainline device tree.
Here the factory boot chain stays whole, and Android 17 is started by a second
stage that the factory chain already knows how to run: the `recovery` partition.

1. The factory U-Boot finds the command `boot-recovery` in `misc` and boots
   `recovery`, with the factory device tree.
2. `recovery` holds our loader: Linux 6.18.63 (WallView's patches and
   configuration), a small ramdisk with busybox and kexec, and `loader/init`.
3. The loader checks the SHA-256 of the Android 17 image and starts it with kexec.
4. Android 17 mounts its system from `stback` and its data from `userdata`.

## Partitions

| Partition | Factory content | What it holds now | Written by |
|---|---|---|---|
| `uboot`, `trust`, `resource`, `kernel`, `boot` | boot chain of Android 8.1 | unchanged | **nobody, ever** |
| partition table | | unchanged | **nobody, ever** |
| `system`, `vendor`, `frp`… | Android 8.1 | unchanged | nobody |
| `recovery` (64 MiB) | factory recovery | the loader | `proba.sh`, `schimba-incarcatorul.sh` |
| `backup` (112 MiB) | | Android 17 kernel + ramdisk + device tree | `proba.sh`, `actualizeaza.sh` |
| `stback` (1 GiB) | `update.zip` | the Android 17 `super` image (system, vendor…) | `proba.sh`, once |
| `cache` (384 MiB) | /cache | first 112 MiB: spare copy of the `backup` image | `actualizeaza.sh rezerva` |
| `userdata` | data of Android 8.1 | /data of Android 17 | `permanent.sh`, once |
| `misc` | empty | boot command, counter, loader log | see below |
| `metadata` | | Android 17's own files | Android 17 |

During the trial stage `userdata` is not touched: Android 17 keeps its data in the
upper 352 MiB of `cache`, and the lower 32 MiB stay a `/cache` that Android 8.1 can
still mount. See [install.md](install.md).

`stback` exists in one copy only and is mounted while Android runs, so it cannot be
rewritten from Android. The kernel, ramdisk and device tree, which are what changed
during all the stability work, live in `backup` and can be replaced over adb.

## `misc`

| Where | What |
|---|---|
| byte 16384 (16 KiB) | the command `boot-recovery`. The factory U-Boot reads it at every power-on and does not clear it. Without it, U-Boot boots factory Android 8.1. |
| sector 2046 | `MYLAN-TRIES=N`, the count of boots that were not confirmed |
| sector 4096 onwards | the loader's own log of its last run |

Android 17 confirms a boot by writing `MYLAN-TRIES=0` when `sys.boot_completed`
becomes 1 (`aosp/init.mylan.rc`, `aosp/mylan_confirm.sh`).

## What the loader decides (version 3)

| Situation | What it starts |
|---|---|
| normal boot | the image in `backup`; if its checksum is wrong, the spare in `cache` |
| more than three unconfirmed boots | the spare first; if its checksum is wrong, `backup` |
| neither passes the check | clears the command in `misc`; U-Boot then boots factory Android 8.1 |

An image is treated as permanent when its command line carries
`mylan.permanent=1`; a spare without it is ignored. Android can tell where it
came from: `ro.boot.mylan_slot` is `backup` or `cache`. Three power cuts within
the first 40 seconds of booting also count as three unconfirmed boots.

The loader is tested in QEMU, on a disk with the panel's partition table:
`test/test_loader.py`, 29 scenarios for version 3.

## Rules that came from accidents

- **Never write `recovery` while the command is in `misc`.** With the command
  present, U-Boot takes its device tree from `recovery`; a half-written one would
  leave the panel without Loader mode. The order is: clear the command, write
  `recovery`, read it back, write the command again. `schimba-incarcatorul.sh`
  does exactly that, and `proba.sh` refuses to write `recovery` otherwise.
- **`pornire-automata.sh da` only from a running, confirmed Android 17**, with
  `recovery` identical to a checked loader and `backup` identical to an image in
  `out/`.
- **Every image is read back after writing** and compared before anything reboots.
- **Scripts that stop half-way must not leave the command cleared.** One did, for
  45 seconds, because `… | head -1` closes the pipe and `set -o pipefail` then
  stops the script. Nothing had been written to `recovery` yet.
- **The Windows adb client cuts its input at the first 0x1A byte** when it reads
  from a pipe. `adb_stream.py` talks to the adb server directly instead.

## What reacts when something hangs

| What hangs | Who reacts |
|---|---|
| the whole kernel | the hardware watchdog (`dw_wdt`): reset in about 30 s |
| one kernel thread, for 60 s | `hung_task_panic`, `softlockup_panic`: panic, reboot in 10 s |
| `system_server` | Android's own watchdog restarts the interface |
| boot never completes | the loader's counter: after three tries, the spare copy |
| Fully closes | Fully's `restartOnCrash` |
| Fully or the page hang while the kernel runs | **nobody** |

The PX30 watchdog cannot be stopped once started (its device-tree node has no
`resets`). The kernel starts it when the driver loads and feeds it itself. When
`mylan_confirm.sh` closes it with `V`, the driver only hands it back to the
kernel, which keeps feeding it. If the kernel freezes, nobody feeds it and the
chip resets. Tested by opening `/dev/watchdog` without the magic close: the panel
reset after 31 s and Android 17 was fully up 49 s later.

The kernel log from before a reset survives in RAM and can be read after the
reboot from `/sys/fs/pstore/console-ramoops-0` (as root). It does not survive a
power cut. The guard uses this to tell a watchdog reset from a panic, a requested
reboot and a power cut ([guard.md](guard.md)).
