# OT 3 — Stop a pump over Modbus

```bash
./lab attack 02_stop_pumps.py            # writes coil 0 = False
./lab attack 02_stop_pumps.py --restore  # back on
```

Watch the HMI: pump 1 goes to STOPPED, speed 0. One unauthenticated coil write
stops raw-water intake. Map it to MITRE ATT&CK for ICS (Unauthorized Command).
