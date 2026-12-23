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
git clone https://github.com/CyberstepsDE/ot-lab.git && cd ot-lab
./lab start      # first run pulls the prebuilt images (~0.8 GB download), then runs the plant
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
| `ot6-approved` | PLC 1 runs the **approved** program `pump_station_v3.st` (`./lab program hash` = MATCH) |
| `ot6-integrator-update [delay]` | loads the integrator update `pump_station_v4.st`: looks fine, then after `delay` (default `3m`; e.g. `1m`, `90s`) its "bearing self-test" overspeeds pump 1 to 130 % while the HMI keeps showing the setpoint |
| `ot7-monitor` | turns on the **Suricata IDS sensor** and the **Zeek sensor** (plant unchanged); `ot3-hardened` turns Suricata on too |

Read the IDS sensor's alerts with `./lab alerts` (`-f` to follow, `json`, `clear`);
see [demos/ot3-suricata.md](../demos/ot3-suricata.md).

### OT 6: program integrity

```bash
./lab program export          # copy PLC 1's running program to exports/ (+ sha256)
./lab program hash            # sha256 running vs approved v3: MATCH / MISMATCH
./lab program diff            # unified diff approved -> running
./lab program load <file.st>  # compile + run any ST file on PLC 1 (e.g. your logic bomb)
./lab program approved        # load the approved v3 again
```

```bash
./lab firmware list                   # the lab firmware images (clean / update)
./lab firmware unpack <clean|update>  # file + binwalk + unsquashfs + strings
./lab firmware compare clean update   # what changed between two images (finds the backdoor)
```

Programs live in the engineering workstation project
`images/ews/projects/aquavia_pumpstation/`: `programs/pump_station_v3.st`
(approved), `backups/pump_station_v2.st`, `incoming/pump_station_v4.st`
(integrator update). Demos: `demos/ot6-*.md`.

### OT 7: watching the plant

```bash
./lab scenario ot7-monitor    # Suricata + Zeek on
./lab baseline [minutes]      # capture normal field traffic, summarise talkers / FCs / registers
./lab capture-field 60 x.pcap # capture the field bridge (run an attack meanwhile)
./lab baseline --compare x.pcap <baseline.pcap>   # only what is NEW vs the baseline
./lab replay <attack>         # recon | stop | overspeed | replay | mitm [s] | upload [file] | dos | all
./lab alerts                  # Suricata
./lab zeek [aquavia|modbus|conn|http|notice] [N|-f|raw]
./lab rules                   # reload aquavia/student-rules/local.rules (your own rules)
```

Demos: `demos/ot7-*.md`.

Check that every scenario still works (good for a TA checking a laptop):

```bash
./lab selftest            # everything (~6 min)
./lab selftest ot6-ot7    # only the OT 6 / OT 7 checks (~2 min, no attack traffic)
```

## Attack scripts

On the attacker (`/attacker/scripts`): `01_recon.py` (read the whole plant, no
login), `02_stop_pumps.py`, `03_overspeed.py`, `04_replay.py`, `05_mitm.py`
(ARP + Modbus man-in-the-middle, run under `ot3-insider`), `06_dos.py`,
`08_openplc_takeover.py` (legacy), `09_program_upload.py` (upload + run an ST
program via the OpenPLC web IDE, lab PLC only). Some are complete (demos); some have gaps for students.

## Troubleshooting

- **`./lab status` shows PLC1 DOWN / Modbus closed** — the runtime did not enter
  RUN mode. Check `docker logs aquavia-plc1` for "Initializing OpenPLC in RUN
  mode". `./lab reset` rebuilds the state.
- **HMI shows no values** — the HMI polls PLC 1 at 10.10.1.10:502 over its field
  NIC; confirm PLC 1 is up (`./lab status`).
- **Attacker can't reach the field** — by design it goes through the firewall.
  For direct field access use `./lab scenario ot3-insider`.

## Images: prebuilt (default) or built from source

`./lab start` uses the prebuilt **linux/amd64** images from GHCR,
`ghcr.io/cyberstepsde/ot-lab/<name>:1.0` (public, no login). If they are not on
the machine yet, it pulls them first (~0.8 GB download, a few minutes), so a fresh
`git clone` + `./lab start` is all a student needs.

```bash
./lab images            # which images the lab uses
./lab update            # pull newer prebuilt images and recreate containers
./lab build             # build everything from source (~20-30 min), use otlab/*:dev
./lab images ghcr       # back to the prebuilt images
./lab images local      # use already-built local otlab/*:dev images
```

`./lab build` runs `aquavia/build-images.sh` and records the choice in
`aquavia/.env` (`IMAGE_PREFIX` / `IMAGE_TAG`, which docker compose reads too).
Use it when GHCR is unreachable, on a non-amd64 machine (e.g. an Apple Silicon
Mac, to avoid emulation), or after changing an image. Cross-build for amd64:
`PLATFORM=linux/amd64 aquavia/build-images.sh`.

### Publishing images (maintainers)

After changing anything under `aquavia/images/` or `aquavia/attacker/`, run the
**publish images** GitHub Actions workflow (Actions -> publish images -> Run
workflow, or `gh workflow run publish-images.yml -f tag=1.0`). It builds natively
on amd64 and pushes `:<tag>` and `:latest` with the repo's own token. Locally
the same is `aquavia/publish.sh` (dry run) / `aquavia/publish.sh --push` (needs
`docker login ghcr.io`). A brand-new package starts **private**: make it public
once in its package settings, or students' pulls fail. CI (`amd64 verify`)
checks both paths on every push: built from source, and a no-login pull from GHCR.

## Licenses

Our code: MIT. Bundled: OpenPLC v3 (GPL-3.0, built from source), FUXA (MIT).
See [`NOTICE`](NOTICE). Both permit redistribution. Reference solutions live in
the separate **private** repo `CyberstepsDE/ot-lab-solutions`, not here.
