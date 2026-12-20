# Stadtwerke Aquavia — OT teaching lab

A small, realistic **water-utility pump station** you can run on one laptop with
one command. Built entirely from open-source parts (OpenPLC, FUXA, Python) — no
third-party pre-packaged images. Used in the Cybersteps OT security weeks
(Module 4). Everything runs in Docker inside a student's Kali VM; it is a sandbox,
isolated, with no connection to any real system.

> **Legal / ethics:** this lab is for authorized, defensive security training only.
> Every device and value is fictional. Attack it here, never anywhere else.

## Quick start

```bash
./lab start      # pull/build + run the whole plant
./lab status     # what is up, which ports, and what is wrong if not
./lab stop       # stop (keeps state)
./lab reset      # wipe back to a clean default plant
```

Then open:

| What | URL | Login |
|---|---|---|
| FUXA control room (HMI) | http://localhost:1881 | — |
| OpenPLC web IDE (PLC 1) | http://localhost:8080 | `openplc` / `openplc` |
| Process historian | http://localhost:8086 | — |

Attacker shell (starts on the IT network):

```bash
docker exec -it aquavia-attacker bash
./lab attack 01_recon.py            # or run a script directly
```

## The plant (Purdue model)

| Level | Network | Hosts |
|---|---|---|
| 4 — IT | `it` 10.10.4.0/24 | office/attacker `.100`, fileshare `.10` |
| 3.5 — DMZ | `dmz` 10.10.35.0/24 | vendor jump host `.10`, historian `.20` |
| 2 — Control | `control` 10.10.2.0/24 | FUXA HMI `.20`, engineering workstation `.30` |
| 1 — Field | `field` 10.10.1.0/24 | PLC 1 pump `.10`, PLC 2 reservoir `.11`, S7-1200 `.20`, energy meter `.21`, OPC UA `.22`, camera `.23`, UPS `.24` |

A **firewall container** is the only path between levels. By default it forwards
almost everything — the plant was never segmented. Students harden it in OT 3/OT 8.

**PLC 1** is real OpenPLC v3 running our Aquavia pump program; the runtime
**starts in RUN mode on boot** (no "Start PLC" click). **PLC 2** is a light Python
Modbus PLC (reservoir level + chlorine dosing with simple physics). The info-only
devices answer recon with a vendor + firmware so OT 2 has real versions to find.

## Scenarios

Switch the plant into the state a demo or exercise needs:

```bash
./lab scenario <name>
```

| Scenario | What it sets up |
|---|---|
| `default` | pump program, permissive firewall (reset state) |
| `ot2-old-firmware` | devices advertise old versions for the inventory/patch exercise |
| `ot3-insider` | attaches the attacker to the **field** network (for MITM) |
| `ot3-hardened` / `ot8-blue` | speed **interlock** in the PLC + **segmented** firewall |
| `stuxnet` / `ot4` | tampered PLC program: HMI shows normal, motor overheats |
| `ot6-integrator-update` | loads an "integrator update" with a hidden change to review |
| `ot7-monitor` | turns on the **Suricata IDS sensor** (plant unchanged); `ot3-hardened` turns it on too |

Read the IDS sensor's alerts with `./lab alerts` (`-f` to follow, `json`, `clear`);
see [demos/ot3-suricata.md](../demos/ot3-suricata.md).

Check that every scenario still works (good for a TA checking a laptop):

```bash
./lab selftest
```

## Attack scripts

On the attacker (`/attacker/scripts`): `01_recon.py` (read the whole plant, no
login), `02_stop_pumps.py`, `03_overspeed.py`, `04_replay.py`, `05_mitm.py`
(ARP + Modbus man-in-the-middle, run under `ot3-insider`), `06_dos.py`,
`08_openplc_takeover.py`. Some are complete (demos); some have gaps for students.

## Troubleshooting

- **`./lab status` shows PLC1 DOWN / Modbus closed** — the runtime did not enter
  RUN mode. Check `docker logs aquavia-plc1` for "Initializing OpenPLC in RUN
  mode". `./lab reset` rebuilds the state.
- **HMI shows no values** — the HMI polls PLC 1 at 10.10.1.10:502 over its field
  NIC; confirm PLC 1 is up (`./lab status`).
- **Attacker can't reach the field** — by design it goes through the firewall.
  For direct field access use `./lab scenario ot3-insider`.

## Building and publishing (maintainers)

Images are built locally on first `./lab start`. To (re)build everything from
source on a fresh machine:

```bash
aquavia/build-images.sh                      # native arch
PLATFORM=linux/amd64 aquavia/build-images.sh # cross-build amd64 (QEMU)
```

To publish pre-built **amd64** images to GHCR so students pull instead of build,
use the guarded publish script (safe by default — prints the commands; only
pushes with `--push`):

```bash
aquavia/publish.sh            # DRY RUN: shows exactly what it would push
aquavia/publish.sh --push     # build + push amd64 to ghcr.io/cyberstepsde/ot-lab/*
```

It needs `gh auth login` (or `docker login ghcr.io`), the repo
`CyberstepsDE/ot-lab` to exist, and **Roman's sign-off** — do not `--push`
otherwise. Afterwards, run the lab from GHCR with no edits:

```bash
IMAGE_PREFIX=ghcr.io/cyberstepsde/ot-lab/ IMAGE_TAG=1.0 ./lab start
```

(the compose image refs are `${IMAGE_PREFIX:-otlab/}<x>:${IMAGE_TAG:-dev}`.)

## Licenses

Our code: MIT. Bundled: OpenPLC v3 (GPL-3.0, built from source), FUXA (MIT).
See [`NOTICE`](NOTICE). Both permit redistribution. Reference solutions live in
the separate **private** repo `CyberstepsDE/ot-lab-solutions`, not here.
