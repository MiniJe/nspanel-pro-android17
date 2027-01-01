# The guard: restarts and measurements show up in Home Assistant

The panel recovers by itself from most failures, which also means it can fail
without anybody noticing. The guard (`paznic/`) is a small container on some
always-on machine in the same network. Every 30 seconds it asks the panel a few
things over adb on Wi-Fi and publishes the answers to an MQTT broker. Home
Assistant picks the entities up through MQTT discovery.

The guard never restarts the panel and writes nothing to its storage. It does
two things to it, once after each boot:

- `adb root`, without which the kernel log from before a reset (pstore) cannot
  be read;
- if `PLAFON_CPU` is set, it writes the CPU frequency cap
  (`scaling_max_freq`), a setting that lives in memory and is lost at every
  reboot. Without `PLAFON_CPU` the guard only reads. See "The CPU frequency cap"
  below.

## What it costs in security

The guard has an adb key of its own, and that key has to be authorised on the
panel. **An authorised adb key is full control of the panel, root included, and
the panel has a microphone.** Whoever controls the machine the guard runs on
controls the panel. Decide whether that is acceptable in your home before you
install it. `paznic/autorizeaza.sh scoate` removes the key again.

## Pieces

| File | Role |
|---|---|
| `paznic.sh` | the loop: find the panel, ask, classify, publish |
| `Dockerfile`, `docker-compose.yml` | Alpine with `android-tools`, `mosquitto-clients`, `jq`; host network; runs as an ordinary user |
| `.env.example` | serial, MAC, network, MQTT password, names, the optional CPU cap |
| `autorizeaza.sh` | run on the PC: fetches the guard's public key over ssh and adds it to `/data/misc/adb/adb_keys` on the panel |
| `ha-automatizari.yaml` | two Home Assistant automations, as an example |

The panel is found by its MAC address in the host's neighbour table and then
recognised by its serial number, so a new DHCP address does not matter. That is
why the container uses the host's network. It listens on nothing reachable from
outside; its adb server stays on `127.0.0.1:5038`.

## Entities

| Entity | From |
|---|---|
| Answers (connectivity) | every poll; goes unavailable if the guard itself stops |
| Booted at, Boot source, Restart cause | once per boot of the panel, retained |
| Temperature | every poll, CPU thermal zone |
| GPU temperature, GPU frequency | every poll |
| CPU load | every poll: the share of time the four cores were not idle since the previous poll |
| Wi-Fi signal, Wi-Fi link speed | every poll, from `cmd wifi status` |
| Free memory | every poll, `MemAvailable` |
| Screen brightness | every poll, as a percentage of the backlight's maximum |
| CPU cap | every poll, `scaling_max_freq` in MHz |
| Dashboard on screen | whether Fully is the foreground activity |

A measurement that could not be read is left out of the message and Home
Assistant keeps the previous value. All of them expire after 150 seconds without
a message, so a silent panel shows as unavailable, not as its last reading. One
poll is a single `adb shell` with a dozen short reads.

## How the cause of a restart is told apart

`ro.boot.bootreason` says `reboot` whatever happened, so the guard reads
`/sys/fs/pstore/console-ramoops-0`, the kernel log of the previous boot.

| What the old log shows | Cause reported | Phone notification |
|---|---|---|
| no log at all | power cut | yes |
| `Kernel panic` near the end | kernel panic | yes |
| `reboot: Restarting system` at the end | requested reboot | no |
| anything else | watchdog reset (freeze) | yes |

It also reports a boot from the spare copy (`ro.boot.mylan_slot` = `cache`) and a
restart of the Android interface without a kernel reboot.

The second automation raises an alarm when the panel has not answered for three
minutes, with a different text when it is the guard that went quiet, and removes
the alarm when the panel answers again.

## The CPU frequency cap

The dashboard this panel shows is animated, and drawing it keeps the four cores
about 44 % busy. With the stock settings (governor `schedutil`, 600 to
1512 MHz) the CPU then jumps between frequencies some 190 times a second and the
regulator sits at up to 1.35 V. Measured on the running panel, two minutes to
settle and one minute of reading for each setting, the animation held 15 frames a
second in all of them:

| Setting | CPU temperature | CPU busy | Regulator |
|---|---|---|---|
| stock, 600 to 1512 MHz | 65.6 to 66.1 °C | 44 % | up to 1.35 V |
| fixed at 1512 MHz | 67.4 °C | 31.5 % | 1.35 V |
| fixed at 1200 MHz | 66.4 °C | 34.9 % | 1.30 V |
| capped at 1008 MHz | 60.8 °C | 46.9 % | 1.175 V |
| capped at 816 MHz | 58.7 °C | 47.1 % | 1.05 V |
| fixed at 600 MHz | 57.1 °C | 52.2 % | 0.95 V |

The heat follows the voltage, not how busy the CPU is: held at its highest
frequency the CPU is least busy and hottest. A cap of 816 MHz takes 7 °C off
and leaves the CPU half idle. Over the first night with the cap (almost 14
hours, same boot) the temperature never passed 62.1 °C, with a median of 59 to
60 °C, and the panel did not restart.

The cap is one line written to `scaling_max_freq`, and the kernel forgets it at
every reboot. Keeping it in the device tree instead would mean rewriting the
boot image. So the guard sets it:

- once per boot of the panel, after Android has finished booting, in the same
  poll in which it sees the new boot id. The boot it was set for is remembered in
  `stare/plafon_boot`;
- only to a value listed in `scaling_available_frequencies`, and it reads the
  value back;
- never again for that boot. If you change the cap by hand afterwards (a test, a
  return to 1512 MHz), the guard leaves it alone until the next boot;
- three attempts per boot. After that it sends one event (Home Assistant only,
  no phone) and gives up until the next boot.

What this costs: the guard is no longer read-only, and the cap depends on the
guard. From boot until the guard's first successful poll the panel runs uncapped
(about 97 seconds in the one boot that was timed), and it stays uncapped for as
long as the guard's machine, the guard or the Wi-Fi link is down. Uncapped is
how the panel ran before, only warmer.

Not measured: how fast the panel answers a touch or loads the page at 816 MHz,
and more than one night at the lower voltage. Each setting in the table was
measured once; the two stock readings differ by 0.5 °C, so differences below
1 °C mean nothing. Room temperature was not measured.

## Tested on the panel

Each with its notification: a requested reboot, a starved watchdog, a forced
panic (`echo c > /proc/sysrq-trigger`), a boot from the spare (counter set to 3),
Wi-Fi off for five minutes, the guard stopped, and the power cable pulled. An
ordinary reboot keeps the panel "not answering" for 38 seconds, below the alarm.

The cap: set by the guard about 97 seconds after the kernel started, when the
power cable was pulled and put back; set again within 3 seconds when the cap was
removed by hand and the guard's marker deleted; left alone for 75 seconds (two
polls) when the cap was removed by hand with the marker in place.

Not tested: the restart of the Android interface, and the event the guard sends
when it cannot set the cap.

**The published `paznic.sh` differs from the one that runs in our home** in one
way: topic prefix, device name and identifier are variables instead of fixed
strings. The published version ran against the panel for four minutes with
`mosquitto_pub` replaced by a stub that prints: it found the panel, read the
cause of the last boot, saw the cap already in place and built the discovery and
state messages. It has never published to a broker, and in that form it has not
set the cap or lived through a reboot of the panel.

## Good to know

- Android forgets an adb key that has not been used for seven days. If the guard
  is down that long, the panel refuses it and shows the authorisation question on
  screen. After two refusals the guard only retries once an hour. Run
  `autorizeaza.sh` again from the PC, whose key is built into the image.
- After `userdata` is erased the key has to be added again.
- "Dashboard on screen" only says that Fully is in front, not that the page is
  alive. Nothing watches for a hung page.
- The messages the guard sends are in Romanian. They are a few strings in
  `paznic.sh`.
- The broker user needs write access to `<TEMA>/#` and to the two discovery
  prefixes listed in `.env.example`, nothing else.
- The guard takes no commands over MQTT. The cap is changed in `.env`, followed
  by `docker compose up -d`.
- Long reading sessions over adb heat the panel (5 to 7 °C in one case). The
  guard's poll is short on purpose; think twice before adding to it.
