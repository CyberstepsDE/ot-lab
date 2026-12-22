# Aquavia lab — demo walkthroughs

One Markdown doc per course demo: the goal, exact commands, expected output and a
screenshot. The deck slides link to these files
(`https://github.com/CyberstepsDE/ot-lab/blob/main/demos/<file>.md`), so they are
the canonical demo reference. Run each from a clean plant (`./lab start`, or
`./lab scenario default`) unless the doc says otherwise.

| Session | Demo | File |
|---|---|---|
| OT 1 | Start the plant, open the control room | [ot1-start-plant.md](ot1-start-plant.md) |
| OT 2 | Capture HMI↔PLC traffic in Wireshark | [ot2-capture.md](ot2-capture.md) |
| OT 2 | Read the whole plant with no login | [ot2-recon.md](ot2-recon.md) |
| OT 2 | Asset inventory: devices + versions (incl. real nmap) | [ot2-inventory.md](ot2-inventory.md) |
| OT 2 | Patch the plant in a maintenance window | [ot2-patch.md](ot2-patch.md) |
| OT 3 | Stop a pump over Modbus | [ot3-stop-pump.md](ot3-stop-pump.md) |
| OT 3 | Overspeed a pump, then the interlock stops it | [ot3-overspeed-interlock.md](ot3-overspeed-interlock.md) |
| OT 3 | Capture and replay a command | [ot3-replay.md](ot3-replay.md) |
| OT 3 | Modbus man-in-the-middle (insider) | [ot3-mitm.md](ot3-mitm.md) |
| OT 3 | Modbus denial of service | [ot3-dos.md](ot3-dos.md) |
| OT 3/7 | Catch the rogue write with Suricata | [ot3-suricata.md](ot3-suricata.md) |
| OT 4 | Stuxnet-style: HMI normal, pump runs hot | [ot4-stuxnet.md](ot4-stuxnet.md) |
| OT 6 | Read it: the PLC program that runs the plant | [ot6-read-it.md](ot6-read-it.md) |
| OT 6 | Analyse an unknown firmware (unpack + diff) | [ot6-firmware.md](ot6-firmware.md) |
| OT 6 | Break it: a PLC logic bomb disguised as an update | [ot6-break-it.md](ot6-break-it.md) |
| OT 6 | Catch it: detect a changed PLC program (hash + diff) | [ot6-catch-it.md](ot6-catch-it.md) |
| OT 7 | Baseline: what normal plant traffic looks like | [ot7-baseline.md](ot7-baseline.md) |
| OT 7 | Read the attacks in the sensor logs | [ot7-read-the-attacks.md](ot7-read-the-attacks.md) |
| OT 7 | Detect: write your own Suricata rules | [ot7-detect.md](ot7-detect.md) |

Screenshots live in `img/`. All commands verified on arm64 / Colima,
scenario `default`, 2026-12-20. Units across the lab: pressure in **mbar**, flow
in **L/s**.
