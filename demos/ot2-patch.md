# OT 2 — Patch the plant in a maintenance window

**Goal:** take a field device down, install new firmware, bring it back, and
check that the inventory and the process reflect the change.

```bash
./lab scenario ot2-old-firmware   # devices advertise OLD versions
./lab attack 07_inventory.py      # BEFORE
./lab patch s7                    # install S7 V4.6.1 (maintenance window)
./lab patch plc2                  # install RTU 1.5.0
./lab attack 07_inventory.py      # AFTER
```

![patch commands](img/ot2-patch-commands.png)

Version changes (`./lab patch <meter|plc2|s7|camera|all>`):

| Device | IP | OLD | NEW |
|---|---|---|---|
| Reservoir RTU (PLC 2) | 10.10.1.11 | `1.4.2` | `1.5.0` |
| Janitza UMG 604 meter | 10.10.1.21 | `2.1` | `2.3` |
| Siemens S7-1200 | 10.10.1.20 | `V 4.2.3` | `V 4.6.1` |
| AXIS P1375 camera | 10.10.1.23 | `10.12.114` | `11.11.73` |

Only the patched devices change; the S7 order number stays (firmware patch, not
a hardware swap):

![inventory after patch](img/ot2-inventory-after.png)

## What the operator sees during the window

Open the FUXA **Reservoir & Chlorine** screen while `./lab patch plc2` runs. The
RTU goes down for a few seconds: the values **freeze with no alarm and no
bad-quality mark**, then live data resumes at the same level — the reservoir does
**not** jump, because PLC 2 now keeps its process state across the restart.

![plant after patch](img/ot2-patch-fuxa-after.png)

Teaching point: a patch window shows up for the operator as frozen values with no
warning — which is why patches are planned with operations. `./lab scenario
ot2-old-firmware` (or `default`) resets the versions to old.
