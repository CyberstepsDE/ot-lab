# OT 3 / OT 7 — Catch the rogue write with Suricata

**Goal:** the defensive half of the attack demos. A Suricata sensor watches the
field network and alerts when a Modbus **write** comes from anyone other than
the HMI — including an insider that the hardened firewall cannot stop.

Verified 2026-12-20: rules tested offline against a converted field capture plus
synthetic sessions, live on arm64 / Colima (the sensor caught a real
`03_overspeed.py` run from the insider), and on every push by the amd64 CI
(`./lab selftest`, "detection" block). Demo B's routed-in path (source 10.10.1.2)
is verified offline only.

## How the sensor sees the traffic

On a Docker bridge each container only sees its own packets, and the HMI talks
to the PLCs **directly over the field network** (its field NIC 10.10.1.5), not
through the firewall. So the sensor (`aquavia-suricata`) runs in the Docker
**host** network namespace and sniffs the Linux bridges of the **field** and
**control** networks — the virtual switch itself. A bridge in promiscuous mode
hands a copy of every frame it forwards to the sniffer, like a SPAN port on a
real switch. The entrypoint finds the bridges by their gateway IPs (10.10.1.1,
10.10.2.1). Image: `aquavia/images/suricata` (Suricata 7, Alpine). Rules:
[`aquavia/images/suricata/rules/aquavia.rules`](../aquavia/images/suricata/rules/aquavia.rules).

| sid | Fires on | ATT&CK for ICS |
|---|---|---|
| 9000101 | FC5/FC15 coil write to a PLC, source not the HMI (pump start/stop) | T0855 Unauthorized Command Message |
| 9000102 | FC6/FC16 holding-register write to a PLC, source not the HMI (setpoints) | T0836 Modify Parameter |
| 9000103/104 | FC22 / FC23 (mask write, read/write multiple), source not the HMI | T0855 |
| 9000111/112 | pump 1/2 speed setpoint > 100 %, **any** source (also a MITM posing as the HMI) | T0836 |
| 9000121/122 | FC43 device identification / FC17 report server ID (fingerprinting) | T0888 Remote System Information Discovery |
| 9000131 | ≥ 30 SYNs to the field in 10 s from one host (scan) | T0846 Remote System Discovery |
| 9000141 | ≥ 100 SYNs to a PLC's port 502 in 5 s (connection flood) | T0814 Denial of Service |

The sensor is **off** in `default` (no noise, no RAM). `ot3-hardened`,
`ot8-blue` and `ot7-monitor` turn it on; `./lab scenario default` turns it off.

## Demo A — defence in depth (OT 3 defend)

```bash
./lab scenario ot3-hardened      # interlock + segmented firewall + IDS sensor on
./lab attack 03_overspeed.py     # from IT: the firewall blocks it (connection fails)

./lab scenario ot3-insider       # now the attacker sits ON the field network
./lab alerts clear
./lab attack 03_overspeed.py --pump 1     # the interlock clamps the speed...
./lab alerts                              # ...and Suricata reports the write
```

Expected `./lab alerts` (fast.log; timestamps in UTC):

```
12/20/2026-18:21:32.901001  [**] [1:9000102:1] AQUAVIA OT rogue Modbus write to HOLDING registers (FC6/FC16) - setpoint change not from HMI [**] [Classification: (null)] [Priority: 1] {TCP} 10.10.1.100:38398 -> 10.10.1.10:502
12/20/2026-18:21:32.901001  [**] [1:9000111:1] AQUAVIA OT pump 1 speed setpoint > 100% (overspeed) [**] [Classification: (null)] [Priority: 1] {TCP} 10.10.1.100:38398 -> 10.10.1.10:502
```

Then the coil write:

```bash
./lab attack 02_stop_pumps.py --pump 1     # -> sid 9000101 (coil write, not from HMI)
./lab attack 02_stop_pumps.py --restore
./lab alerts json                          # same alerts as JSON, with the ATT&CK id
```

```
{"time":"2026-12-20T18:21:32.901001+0000","src":"10.10.1.100","dst":"10.10.1.10","sid":9000102,"alert":"AQUAVIA OT rogue Modbus write to HOLDING registers (FC6/FC16) - setpoint change not from HMI","attck":"T0836"}
```

Talking points: the firewall stopped the IT attacker, the interlock limited the
damage, and **only monitoring saw the insider**. Each layer covers a gap in the
others. The HMI polls PLC 1 and PLC 2 every second the whole time and raises
**no** alert: the rules allow-list the one host that may write.

```bash
./lab scenario default           # back to the clean plant, sensor off
```

## Demo B — quick version on the default plant (OT 7 warm-up)

```bash
./lab scenario ot7-monitor       # sensor on, plant unchanged (permissive firewall)
./lab attack 02_stop_pumps.py --pump 1
./lab alerts
./lab attack 02_stop_pumps.py --restore
```

The alert's source is **10.10.1.2**, the firewall: it NATs traffic it routes in
from IT, so on the field network "source = firewall" means "came from another
zone". A good prompt for students: what would you need (firewall logs, no NAT)
to see the real attacker IP?

## Reading the alerts

| Command | Shows |
|---|---|
| `./lab alerts` / `./lab alerts 50` | last 20 / 50 lines of `fast.log` |
| `./lab alerts -f` | follow live (Ctrl+C to stop) |
| `./lab alerts json` | alerts from `eve.json`, one compact JSON line each |
| `./lab alerts clear` | empty both logs (before a demo) |
| `./lab logs suricata` | sensor log + live alerts mirrored to stdout |
| `./lab status` | `ids sensor: ON (N alerts ...)` line |

Raw files inside the container: `/var/log/suricata/fast.log`, `eve.json`,
`suricata.log` (`docker exec -it aquavia-suricata sh`).

## Gotchas (good teaching moments)

- **Suricata numbers Modbus registers from 1**, the protocol from 0: on-wire
  holding register 10 (pump 1 speed) is `address 11` in a rule.
- The **MITM** (`05_mitm.py`) keeps the HMI's IP, so the "not from HMI" rules
  stay silent; only the value rule (sid 9000111, > 100 %) can catch a tampered
  write. Not CI-verified for the MITM path — show it as a discussion point.
- Rules only see what crosses the field/control bridges. Writes inside a PLC
  container (`localhost`) are invisible, as on a real network.
