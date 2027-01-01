# Android 17 on the SONOFF NSPanel Pro, without touching the factory bootloader

A two-stage way to run Android 17 on a SONOFF NSPanel Pro (the 86 mm model, Gen 1,
Rockchip PX30), plus what it took to make it run for more than an hour and a half.

This is **not** a new port. Android 17 for this panel is the work of
[basilfx/NSPanel-Pro-Hacking](https://github.com/basilfx/NSPanel-Pro-Hacking); the
loader idea comes from [bzumik1/wallview](https://github.com/bzumik1/wallview).
What this repository adds:

- **An install path that leaves the factory boot chain alone.** U-Boot, `trust`,
  `boot`, `kernel`, `resource` and the partition table are never written. A small
  Linux in the `recovery` partition verifies the Android 17 image and starts it with
  kexec. The panel's Loader mode (BOOT button + USB) therefore keeps working whatever
  happens to the rest.
- **Two copies of the system and a boot counter.** If the image does not come up
  three times in a row, the loader starts the spare copy.
- **Stability findings.** On our panel the base image froze or panicked after
  4 minutes to 5 hours. Removing the deep CPU idle states from the device tree and
  fixing a touch-driver bug stopped that. See [docs/stability.md](docs/stability.md).
- **A guard** that tells Home Assistant when the panel restarts and why, reports
  temperatures, load and Wi-Fi signal, and can keep the CPU capped at a cooler
  frequency.

No images are published here. They would contain an adb key and SONOFF firmware.
You build your own, from your own panel's backup, as in the two base projects.

## Status

| | |
|---|---|
| Tested on | one panel, NSPanel Pro 86 Gen 1, between 2026-12-27 and 2026-12-31 |
| Longest runs | 8 hours on the test image; 16 h 12 min on the final setup, open on a desk; then 16 h 48 min assembled, on mains, on Wi-Fi only, still running when read. All idle on a dashboard |
| In the wall | **not yet**: the assembled panel runs on mains at a temporary spot, not in its wall box |
| Wi-Fi at that temporary spot | four link drops in the first seven hours (31 s to 12 min), each recovered without a restart; cause not known |
| Heavy graphics load | 45 minutes at 400 MHz GPU on the fixed image; the unfixed image died after 10–11 minutes |
| Cause of the freezes | **not understood**, only avoided (no deep idle; GPU now pinned at 200 MHz) |
| Speaker and microphones | work, driven straight through ALSA from the PC: the speaker was heard, the two digital microphones hear a voice 30 dB above the room. Not tested through Android |
| Zigbee | the radio answers, scans and forms a network; **no device was ever paired** |
| Rescue through Loader mode | reading was tested; **writing was never tried** |
| Return to factory Android 8.1 | automatic during the trial stage; after the permanent stage only through Loader mode, untested |

Read [docs/known-limits.md](docs/known-limits.md) before you decide to try any of it.

## Warning

You can turn the panel into a brick. Ours was open on a desk, powered from USB,
for all of the work, and was assembled and put on mains only at the end; an opened
panel must never be connected to mains. Make a full
backup first and keep two copies of it. Every script that writes to the panel
refuses to do so until you set an environment variable that says you mean it.

Most of the code and of this documentation was written by an AI assistant
(Claude), driven and checked by the owner of the panel, and tested on that one
panel. Treat it as a lab notebook that happens to work, not as a product.

## How it boots

```
power on
  └─ factory U-Boot      reads "boot-recovery" from misc
       └─ recovery       our loader: Linux 6.18 + busybox + kexec, factory device tree
            ├─ checks the SHA-256 of the image in `backup` (spare copy: start of `cache`)
            ├─ counts unconfirmed boots in misc
            └─ kexec ──▶ Android 17    system in `stback`, /data in `userdata`
                              └─ on boot completed: counter back to zero
```

Details: [docs/how-it-works.md](docs/how-it-works.md).

## Where to start

1. [docs/build.md](docs/build.md): what you need and how the images are made.
2. [docs/install.md](docs/install.md): the reversible trial first, then the three
   permanent steps.
3. [docs/recovery.md](docs/recovery.md): what to do when it does not boot, and what
   must never be written.
4. [docs/stability.md](docs/stability.md): the crashes, the measurements, the fix.
5. [docs/guard.md](docs/guard.md): restart notifications and measurements in
   Home Assistant, and the CPU frequency cap.
6. [docs/peripherals.md](docs/peripherals.md): speaker, microphones and the
   Zigbee radio.
7. [docs/timeline.md](docs/timeline.md): the whole story, in order.

## Language

The scripts, their comments and their messages are in Romanian. They were tested
on the panel in that form, several of them write partitions, and the panel was
about to be closed and mounted on a wall, so they were published as tested rather
than translated and left untested. The sound and Zigbee scripts came later and
follow the same habit. The documentation is in English. A short
glossary:

| Script | What it does |
|---|---|
| `impacheteaza.sh` | packs the built images for the panel |
| `proba.sh` | trial stage: `verifica` check, `scrie` write, `porneste` start, `reia` resume, `revino` go back |
| `pornire-automata.sh` | automatic boot into Android 17: `stare` status, `da` on, `nu` off |
| `permanent.sh` | moves /data to `userdata` (erases the factory data) |
| `actualizeaza.sh` | updates the system image from running Android 17; `rezerva` spare copy, `repara` repair |
| `schimba-incarcatorul.sh` | replaces the loader in `recovery` |
| `varianta-stabil.sh`, `varianta-permanent.sh`, `limita-gpu.sh` | make the image variants |
| `compileaza-kernel.sh` | rebuilds the kernel with `kernel-patches/` |
| `salvare/salvare.sh` | rescue: reads the panel in Loader mode |
| `paznic/` | the guard |
| `sunet.sh`, `sunet/` | sound: `pregateste` prepare, `stare` status, `deschide` open, `difuzor` speaker, `microfon` microphone, `bucla` loop, `curata` clean up |
| `voce.sh` | the panel speaks and listens: `apel` call, `spune` say, `intreaba` ask (Windows only) |
| `zigbee/ezsp.py` | Zigbee radio: `stare` status, `ecou` echo, `energie` energy scan, `retele` networks, `memorie` stored network, `retea` trial network |
| `urmareste.sh`, `stres.sh`, `placa-video.sh`, `stari-repaus.sh`, `viteza-memorie.py`, `porneste-*.sh` | the lab: monitoring, memory stress, GPU load, idle states, DDR speed |

Where a comment in a script points to a section of "README", it means the
original Romanian notes; the matching page is under `docs/`.

Words you will meet in messages: *panou* panel, *încărcător* loader, *copie* backup,
*rezervă* spare, *pornire* boot, *scrie* write, *citește* read, *stare* status,
*acord* consent, *probă* trial or test, *zonă* partition.

## Configuration

Copy `config.example.env` to `config.env` and fill in your panel's serial number
and the path of your backup. The scripts stop if it is missing. `config.env`, the
`out/` folder and the guard's `.env` are in `.gitignore`: they describe your panel
and your home. `out/` in particular fills up with logs that contain your Wi-Fi
name and the networks around you.

## Credits and licence

- [basilfx/NSPanel-Pro-Hacking](https://github.com/basilfx/NSPanel-Pro-Hacking),
  commit `91b356d`: the Android 17 device tree, kernel configuration and patches,
  and the build scripts this work sits on. MIT.
- [bzumik1/wallview](https://github.com/bzumik1/wallview), commit `45099d5`: the
  kernel patches and configuration used for the loader, the notes on what the
  factory U-Boot reads, and the hard-won rule about not writing `recovery` at the
  wrong moment. MIT.

This repository is MIT, except `kernel-patches/` and `diag/earlycon-pram.c`, which
follow the Linux kernel's GPL-2.0. See [LICENSE](LICENSE).
