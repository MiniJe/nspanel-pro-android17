# The guard: restarts show up in Home Assistant

The panel recovers by itself from most failures, which also means it can fail
without anybody noticing. The guard (`paznic/`) is a small container on some
always-on machine in the same network. Every 30 seconds it asks the panel a few
things over adb on Wi-Fi and publishes the answers to an MQTT broker. Home
Assistant picks the entities up through MQTT discovery.

The guard only reads. It restarts nothing and changes nothing on the panel, with
one exception: `adb root`, once after each boot of the panel, without which the
kernel log from before a reset (pstore) cannot be read.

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
| `.env.example` | serial, MAC, network, MQTT password, names |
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
| Temperature | every poll |
| Dashboard on screen | whether Fully is the foreground activity |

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

## Tested on the panel

Each with its notification: a requested reboot, a starved watchdog, a forced
panic (`echo c > /proc/sysrq-trigger`), a boot from the spare (counter set to 3),
Wi-Fi off for five minutes, the guard stopped, and the power cable pulled. An
ordinary reboot keeps the panel "not answering" for 38 seconds, below the alarm.

Not tested: the restart of the Android interface.

**The published `paznic.sh` differs from the one that was tested** in one way:
topic prefix, device name and identifier are now variables instead of fixed
strings. The changed version passed a syntax check and a check of the discovery
messages it builds, but has not run against a panel.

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
