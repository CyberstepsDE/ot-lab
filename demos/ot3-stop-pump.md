# OT 3 — Stop a pump over Modbus

**Goal:** one unauthenticated coil write stops raw-water intake.

```bash
./lab attack 02_stop_pumps.py            # writes coil 0 = False
./lab attack 02_stop_pumps.py --restore  # back on
```

Watch the HMI: pump 1 goes to STOPPED, speed 0. Map it to MITRE ATT&CK for ICS
(**T0855 Unauthorized Command Message**). No credentials, no alarm on the write
itself — only the process effect is visible.
