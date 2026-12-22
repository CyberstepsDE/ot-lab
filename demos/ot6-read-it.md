# OT 6 — Read it: the PLC program that runs the plant

**Goal:** read the real control logic of pump station PLC 1, map every Modbus
register to what it does, and spot what is unsafe or missing — the baseline for
"Break it" and "Catch it".

The engineering workstation keeps the project files (served read-only on the
EWS, and in this repo under
[`aquavia/images/ews/projects/aquavia_pumpstation/`](../aquavia/images/ews/projects/aquavia_pumpstation)):

| File | What it is |
|---|---|
| `programs/pump_station_v3.st` | the **approved** program, in production |
| `backups/pump_station_v2.st` | the previous version (backup) |
| `incoming/pump_station_v4.st` | an "integrator update" waiting to be installed (OT 6 "Break it"/"Catch it") |
| `integrator_notes.txt`, `plc_connection.ini` | site notes + the shared vendor login |

## Export what PLC 1 is actually running

Do not trust the file on disk — read what the PLC runs:

```bash
./lab scenario ot6-approved     # put PLC 1 on the approved v3 program
./lab program export
```

Expected:

```
PLC1 runs:  pump_station_v3.st  ("Aquavia Pump Station v3.0")
exported:   exports/plc1-running-YYYYMMDD-HHMMSS.st
sha256:     042a2e20b036fa41110927c99e6fdfbeea8083b22ded2c845daa2789fc59fa34
```

Open the exported file (or `programs/pump_station_v3.st`). It is ~160 lines of
IEC 61131-3 Structured Text; read the header comment first — it documents the
whole Modbus map.

## The register map (read it from the program header)

| Modbus | Addr | Variable | Meaning |
|---|---|---|---|
| Coil (FC1/5) | 0 | `pump1_start` | 1 = run pump 1 |
| Coil | 8 | `pump2_start` | 1 = run pump 2 |
| Holding (FC3/6/16) | 10 | `pump1_speed_in` | pump 1 speed command, 0–100 % |
| Holding | 20 | `pump2_speed_in` | pump 2 speed command, 0–100 % |
| Input (FC4) | 2 | `pressure_out` (`pressure_discharge`) | station discharge, mbar |
| Input | 10 | `pump1_speed_out` | pump 1 actual speed, % |
| Input | 11 | `pump1_temp` | pump 1 motor temperature, °C |
| Input | 12 | `pump1_pressure` | pump 1 head, mbar |

(Full list in the program header; PLC 2 reservoir/chlorine is a separate device
at 10.10.1.11.) **Note the addressing:** these are OpenPLC/protocol addresses,
numbered from 0. Suricata numbers Modbus registers from 1, so on-wire HR 10
appears as "address 11" in the IDS rules — remember this in OT 7.

## What the logic does (pump 1)

```iecst
IF pump1_start THEN
  pump1_speed_out := pump1_speed_in;              (* actual speed follows the command *)
  pump1_pressure  := 2658 + 11 * pump1_speed_out; (* head ~11 mbar per % *)
  pump1_temp_target := 15 + (pump1_speed_out * 4) / 5;  (* 55 C at 50 % *)
```

The HMI reads `pump1_speed_out` / `pump1_pressure` / `pump1_temp` from the input
registers. In the approved program these are the **real** values — the control
room sees the truth. Hold that thought for "Break it".

## What is unsafe or missing (the review)

- **No speed clamp on pump 1.** `pump1_speed_out := pump1_speed_in` with no
  upper limit — an operator (or attacker) can write 9999 and the pump obeys.
  (Pump 2 *does* clamp at 100 %; pump 1 does not — the FAT flagged it and it was
  "deferred", see `integrator_notes.txt`.) This is the overspeed attack in OT 3.
- **No authentication.** Every coil and holding register is writable over
  Modbus TCP with no login.
- **Shared vendor password**, never rotated, sitting in `plc_connection.ini`
  (`openplc/openplc` for the web IDE; `Pumpe2019!` for the jump host).

Ask an AI assistant to help read it — see
[`../exercises/ot6/ai-review-prompt.md`](../exercises/ot6/ai-review-prompt.md)
(Prompt 1). Verify its answer against the code; do not trust it blindly.

Next: [ot6-break-it.md](ot6-break-it.md) (write a tampered update),
[ot6-catch-it.md](ot6-catch-it.md) (detect a changed program).
