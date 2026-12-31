# Stability: what crashed, what was measured, what stopped it

One panel, four days. Everything below is from that one device; where something
is an inference and not a measurement, it says so.

## Short version

- With the image as first built, the panel froze or panicked after 4 minutes,
  20 minutes, 85 minutes or 5 h 15 min. No pattern in the times.
- Our best reading is that the freezes need **two things together**: the deep CPU
  idle states (`cpu-sleep`, `cluster-sleep`) and GPU activity. Without deep idle,
  a heavy GPU load that used to kill the panel in about ten minutes ran for 45,
  twice. With deep idle forced and the GPU almost idle, 25 minutes passed without
  a crash. That is a handful of runs, not a proof.
- With the deep idle states removed from the device tree (the cores only use WFI),
  the panel ran 7 h 48 min, then 8 hours, then 45 minutes of heavy GPU load at
  400 MHz, then 10 h 42 min overnight on the final setup.
- **Why** the two together freeze the chip is not known.
- A separate bug made the panel panic when touched with the whole palm: an
  out-of-bounds read in the touch driver. Fixed by a small patch.
- The GPU is now pinned at 200 MHz. That was a preference, not a necessity: the
  dashboard reaches its frame rate at 200 MHz and the panel runs cooler.

## The crashes

| When (2026-12) | Uptime | What | Kind |
|---|---|---|---|
| 27, 22:40 | 20 min | reboot, no log kept | unknown |
| 28, 04:52 | 85 min | all four cores fault within 0.1 ms in `ipi_handler`, right after waking from idle | panic |
| 28, 13:19 | 5 h 15 min | everything constant until the last sample, then silence; hardware watchdog reset | freeze |
| 28, 15:38 | about 32 min | same | freeze |
| 28, 17:29 | 11 min of GPU load at 400 MHz | same | freeze |
| 28, 18:47 | 26 min of GPU load at 300 MHz | same | freeze |
| 28, 19:59 | 10 min of GPU load at 400 MHz, GPU power domain forced on | `kernel BUG at kernel/time/hrtimer.c:1889` on a core just woken from idle | panic |
| 29, 04:39 | 8 h 35 min | `UBSAN: array index out of bounds` in the touch driver, when the screen was touched | panic, different bug |

In every case the hardware watchdog or the panic brought the panel back by itself
and, during the trial stage, into factory Android 8.1.

## Hypotheses that did not hold

**`cluster-sleep` alone.** The first panic was on the wake-up path, so the shared
idle state was disabled. The panel then froze after 5 h 15 min instead. Later the
state was forced on purpose, 5.2 million entries in 25 minutes, with no crash,
but that run had an almost idle GPU.

**Memory (DDR speed or voltage).** `stressapptest` (built from AOSP, run from RAM
so that it never writes to flash) found no error in 15 minutes at 666 MHz or at
450 MHz, 2 to 2.7 TB each. A retention test (600 MB left untouched for 240 s, six
rounds) found no difference.

**Heat.** A run with only WFI at a fixed 400 MHz GPU held for 45 minutes at an
average of 75 °C, hotter than the runs that crashed after 10 minutes.

**GPU frequency by itself.** Factory Android 8.1, with its Mali driver, ran the
same heavy page for 45 minutes with the GPU at 480 MHz half of the time, up to
81.5 °C. The hardware can do the high speeds.

**Switching the GPU power domain.** Panfrost turns the domain off after 50 ms of
idle; the factory driver waits longer and Rockchip stopped doing it altogether on
the PX30S. With the domain forced on, the panel still panicked after 10 minutes.

## What the two panics have in common

Both are in `hrtimer_interrupt`, on the path a core takes when it is woken from
idle by the broadcast timer: the first code a freshly woken core runs, while it
refills its caches from memory.

The first one can be explained by a single flipped bit in one instruction
(`tbz w9, #0` at `hrtimer_interrupt+0x344`, bit 6): the branch then lands on the
function's return sequence without restoring registers, which gives exactly the
register values in the log. All four cores executed the same wrong instruction,
which is why they fell together. This is deduced from the registers, not read
from memory.

The second read a zero where a healthy kernel never has one.

Working hypothesis, **not confirmed**: data read wrongly at the moment of waking
from deep idle, while the GPU draws on the same supply (`vdd_log`) or the same
bus. All three crashes under the heavy page came in its "bursts" phase, when the
cores fall asleep and wake many times a second.

## GPU frequency under load, before the fix

`placa-video.sh <MHz> [minutes]` shows a heavy page (`stres/gpu.html`: blurred
layers; the WebView has no WebGL) and keeps the GPU busy.

| GPU limit | Result | Temperature, average / peak |
|---|---|---|
| 400 MHz | frozen after 11 min | 70 / 74 °C |
| 300 MHz | frozen after 26 min | 66 / 70 °C |
| 200 MHz | 45 min, no crash | 61 / 68 °C |

One run each. The freeze comes sooner the faster the GPU runs, but there is no
proven threshold: at 200 MHz it might only come later.

## The fix that held

`varianta-stabil.sh` deletes `cpu-idle-states` from the four CPU nodes of the
device tree. `/sys/devices/system/cpu/cpu0/cpuidle` then does not exist and the
cores only use WFI. Nothing else changes.

| Run | Result |
|---|---|
| dashboard overnight, deep idle disabled at run time, GPU free (200–400 MHz) | 7 h 48 min, ended by the touch bug |
| dashboard, image without deep idle, touch fix in | 8 hours, 937 samples, 65.8–73.8 °C |
| heavy page at 400 MHz, same boot | 45 min, average 79.3 °C, peak 83.1 °C |
| final setup (GPU pinned at 200 MHz, /data in `userdata`), idle on the dashboard | 10 h 42 min overnight, average 68.0 °C, peak 72.9 °C, kernel log clean; the same boot reached 16 h 12 min before it was unplugged |
| the same setup, assembled, on mains, on Wi-Fi only (not yet in its wall box) | 16 h 48 min and still running; evening average 72 °C, night 68 °C; four Wi-Fi link drops, no restart, kernel log clean |

The cost is power: the cores never sleep deeply. On a panel fed from mains that
matters little; the chip idles at about 68 °C on an open board. The 83 °C peak
under load is close to the 88 °C at which the test stops itself, so a heat sink is
worth thinking about. Closed in its case and on a wall the panel will run warmer
than these numbers.

## The touch panic

The CST226SE controller sometimes reports six touches. The driver
(`drivers/input/touchscreen/hynitron_cstxxx.c`) then looks for a control byte at
`buf[6 * 5 + 2]`, past the end of its 28-byte buffer. The Android kernel is built
with `CONFIG_UBSAN_TRAP`, so the read is a panic. The same code is in mainline;
the factory driver ignores such reports.

`kernel-patches/0020-input-hynitron-cstxxx-ignore-reports-with-too-many-touches.patch`
ignores a report with more than five touches and logs one line. Confirmed on the
panel: palm on the screen, `cst3xx: 6 touches, report ignored` in the log, no
reboot.

## Factory against port, for reference

- Same in both: `vdd_log` (1.1 V minimum), regulator mode, the 1200 MHz PLL, bus
  clocks, the GPU clock divider.
- Different: the GPU driver (Mali kbase against Panfrost); how the GPU power
  domain is handled; DDR frequency (the factory system varies it between 194 and
  666 MHz, ours stays at 666).
- The factory device tree and factory Android use the same idle states with the
  same parameters and do not crash. That is the strongest argument that the
  problem is in how the port combines them with the GPU, not in the hardware.

## Not tried

- 400 MHz with only `cpu-sleep`, and with only `cluster-sleep`, under GPU load.
- DDR at 450 MHz under GPU load with deep idle on.
- The Mali driver on Android 17. The kernel side looks feasible; the closed
  user-space side exists only up to Android 14.
- Any long run under load at 200 MHz with deep idle on.
