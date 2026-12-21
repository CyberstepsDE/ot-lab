# OT-Lab rebuild — status report

Branch: `rebuild-own-lab`. The Aquavia lab was rebuilt from open-source parts
(no LabShock images). Tested on Roman's Mac (arm64, Colima). Below: what is
built, what is tested vs not, the MITM result, licenses, RAM, and what remains
before the decks can be written against it.

## What's built (all our own)

| Piece | Image | Status |
|---|---|---|
| PLC 1 pump station | `otlab/plc` — OpenPLC v3 **from source** | built, tested; **auto-starts in RUN mode on boot** (old "Start PLC" bug gone) |
| PLC 2 reservoir/chlorine | `otlab/plc2` — Python Modbus + physics | built, tested |
| HMI | `otlab/hmi` — FUXA **from source** (v1.3.6) | built, tested; **live data** flows HMI↔PLC |
| Info devices | `otlab/devices` — S7-1200, Janitza meter, OPC UA, AXIS camera, APC UPS | built, tested; recon fingerprints each |
| Historian | `otlab/historian` — polls PLCs, web + API | built, tested |
| Engineering workstation | `otlab/ews` — projects folder + fake vendor password | built, tested |
| Firewall / router | `otlab/firewall` — Purdue L3, permissive↔segmented | built, tested |
| Attacker | `otlab/attacker` — Kali-style tooling + scripts | built, tested |
| `./lab` wrapper | start/stop/reset/status/scenario/attack/selftest | built, tested |

Networks: Purdue `it / dmz / control / field`, firewall is the only path between
them (permissive by default; `segmented` ruleset for the hardened scenarios).

## Tested (locally, arm64 / Colima)

`./lab selftest` passes (9 checks): PLC auto-start in RUN mode, pump physics,
PLC 2 reporting, FUXA serving, historian serving, the stuxnet forge (HMI shows
50 while the motor heats), the hardened **interlock** (overspeed clamped ≤60),
and firewall **segmentation** (attacker on IT blocked from the field).

Also verified by hand, end to end, with screenshots in `demos/img/`:
- **OT 1** — `./lab start`, FUXA shows the live plant.
- **OT 2** — `01_recon.py` reads the plant unauthenticated; `07_inventory.py`
  fingerprints every device incl. the Siemens `6ES7 212-1AE40-0XB0`.
- **OT 3** — stop pump (coil), overspeed (HMI pegs + pressure wild), then the
  interlock stops the same attack.
- **OT 3 MITM** — see below.
- **OT 4** — stuxnet program: HMI normal, motor overheats.

## MITM result — **WORKS, reliably**

The old `05_mitm.py` was rewritten to the robust NFQUEUE approach (kernel
forwards, scapy rewrites in flight; no userland re-send race). In the
`ot3-insider` scenario the attacker joins the field network, ARP-spoofs the PLC
and HMI, and rewrites speed writes in flight. Proven live: setting the pump
speed on the HMI to 68 was silently rewritten to 9999 before reaching the PLC —
the operator sees their value, the pump overspeeds. This beat the plan's
"half a day or document as demo-only": it is reliable on Colima/arm64. Still to
confirm on native amd64 / a real Kali VM (see below).

## Licenses — confirmed, redistribution OK

- **OpenPLC v3 runtime: GPL-3.0.** Built from upstream source in the Dockerfile;
  not modified in place; the ST program is loaded as user data. The image ships
  the corresponding source (it clones + builds it). Redistribution is fine.
- **FUXA: MIT.** Built from source (v1.3.6). Redistribution fine.
- Our code: MIT, with a `NOTICE` crediting both. The public repo can be published.

## RAM footprint — ~360 MiB

Whole plant idle: ~360 MiB total (FUXA 64, OPC UA 82, PLC1 50, the rest small).
Well under the 3 GB target. The optional **Suricata IDS sensor** adds ~16 MiB
idle (capped at 256 MiB; image 186 MB) and is off unless a monitoring scenario
turns it on. Image sizes on disk are larger (PLC 1.4 GB, HMI
0.97 GB) because they build from source; a multi-stage slim-down is a nice-to-have.

## Not yet tested / remaining before decks

1. **Native amd64 / Kali-VM run.** Everything was tested on arm64 (Colima). The
   images are multi-arch-safe (python/node/debian source builds), but a real
   amd64 run — and the MITM on a real Kali VM — must be confirmed. Needs an
   amd64 box or Kali VM.
2. **GHCR publish.** Images are local (`otlab/*:dev`). Publish commands are in
   `aquavia/README.md`; **not pushed** (needs Roman's go + the GitHub repo created).
3. **HMI screens — now Aquavia, multi-screen.** Rebranded to "Aquavia /
   Stadtwerke Aquavia — Pump Station". PLC 2 is wired in as a second Modbus
   device (12 tags polling live). A new **Reservoir & Chlorine** screen was built
   (dark control-room theme, 6 live tiles: level, chlorine, turbidity, inflow,
   outflow, dose) and a **navigation menu** switches Pump Station ↔ Reservoir.
   **Reservoir + Chlorine trend charts** and **3 alarms** (overspeed, reservoir
   low, chlorine low) were added; the header alarm badge fires live. Remaining
   polish: a dedicated full-screen alarms/trends view and a plant "overview"
   screen, and cleaning the oil-&-gas leftover labels ("DIRTY FILTERS") baked in
   the pump screen's SVG. The pump + reservoir screens cover the OT 1 demo today.
4. **Info-device depth.** The S7-1200 answers identification (recon fingerprints
   it); it is not a full S7 server (no data blocks). OPC UA is anonymous/NoSecurity
   and exposes values + a version node, but the recon doesn't yet pull the version
   string cleanly (build-info node). Both are fine for the inventory exercise.
5. **Week-2-only hosts** (jump-host, fileshare) are present as banners; their full
   remote-access role (OT 8) is a placeholder.
6. **Monitoring:** the Suricata sensor is built (see below); Zeek for OT 7 is not.
7. **ot2-old-firmware** scenario currently just sets the permissive firewall;
   wiring the devices to flip to older version strings is a small to-do.
8. **Old dirs** `labs/`, `legacy/`, `attacker/`, `overlays/` (LabShock-based) and
   the old `GUIDE.md` / `PLAN.md` / `Makefile` were removed before the repo went
   public (still in git history).

## Bottom line

OT 1, OT 2, OT 3 (incl. the MITM) and OT 4 can be demoed on this lab today on
arm64. Before the decks are finalised: confirm one amd64/Kali run, and rebuild
the FUXA screens for Aquavia (item 3) if the decks lean on the control-room
visuals. Everything else on the list is polish that can land alongside the decks.

## Post-rebuild fixes (2026-12-20)

Fixed from the OT 2 demo-capture findings (branch `rebuild-own-lab`):

- **nmap `modbus-discover`** now returns cleanly against the Python Modbus
  devices (was hanging): pymodbus 3.6.9 dropped the 8-byte FC17 frame; the meter
  and PLC 2 now answer Report Slave ID.
- **nmap `s7-info`** shows **Version 4.2.3** (was 32.80.117): the fake S7 now
  serves a real SZL 0x0011 basic-firmware record and 34-byte 0x001C records.
- **`./lab patch plc2`** no longer resets the reservoir sim — PLC 2 keeps its
  process state on a volume across the restart (FUXA no longer jumps 73 %→60 %).
- **Inventory** skips the Docker gateway `10.10.1.1`; camera/UPS/etc. no longer
  leak the `Werkzeug` Server header.
- **Units** aligned to **mbar** (pressure) and **L/s** (flow) across the ST
  program, `./lab status`, the attack scripts and the FUXA gauges (were kPa).
- **`lab.sh`** heredoc Modbus reads run under a watchdog (two outages came from
  these hanging); `./lab attack` works without a TTY; `selftest` now has 12
  checks (adds nmap modbus-discover, nmap s7-info, patch-keeps-state).
- **RAM:** the whole plant is ~360 MiB — keep Colima at **4 GB**, never 10 GB on
  a 16 GB Mac.

Demo docs: `demos/` now has one doc per course demo, with verified commands,
expected output and screenshots; the deck slides link to them.

### Deck screenshots to re-shoot
- OT 2 **nmap s7-info**: any slide showing `32.80.117` → now `Version: 4.2.3`.
- OT 2 **nmap modbus-discover**: previously a timeout → now returns the Janitza /
  Aquavia device identification.
- OT 2 **inventory**: no longer lists `10.10.1.1 [OpenPLC-web]`.
- OT 1 / status / recon: any gauge or line quoting **kPa** or **m³/h** → now
  **mbar** / **L/s**.
- OT 2 **patch**: the FUXA reservoir no longer drops ~13 points after the patch.

## IDS sensor (Suricata) — 2026-12-20

- `aquavia/images/suricata` (Suricata 7.0.8 on Alpine), compose service
  `suricata` in profile `ids`: **off** in `default`, **on** in `ot3-hardened`,
  `ot8-blue`, `ot7-monitor`.
- **Mechanism:** runs in the Docker host network namespace and AF_PACKET-sniffs
  the **field** and **control** Linux bridges (found by their gateway IPs
  10.10.1.1 / 10.10.2.1). A promiscuous bridge hands the sniffer every frame it
  forwards, so the sensor sees HMI→PLC (direct on the field bridge, never through
  the firewall), the insider attacker, and anything the firewall routes in
  (arrives NATed as 10.10.1.2). Sharing the firewall's namespace would have
  missed HMI→PLC and the insider.
- **Rules** (`rules/aquavia.rules`, 11, ATT&CK-tagged): rogue writes FC5/15,
  FC6/16, FC22, FC23 from anyone but the HMI; speed setpoint > 100 % from
  anyone; FC43/FC17 fingerprinting; scan; Modbus SYN flood. Suricata numbers
  Modbus registers from 1 (wire register 10 = rule `address 11`).
- **RAM:** ~16 MiB idle, `mem_limit: 256m`.
- `./lab alerts [N|-f|json|clear]`, `./lab logs suricata`, a line in `./lab status`.
- **selftest** (CI): in `ot3-hardened` + `ot3-insider`, an FC6 9999 write and an
  FC5 write from 10.10.1.100 must raise sids 9000102, 9000101 and 9000111, and
  the HMI's polling must raise no rogue-write alert.
- Note: the lab now ships a baseline ruleset. If OT 7 has students write rules,
  give them `ot7-monitor` and have them extend/replace `aquavia.rules`.
