# OT 3 — Capture and replay a Modbus command

**Goal:** show Modbus has no sequence numbers or message authentication — a
recorded write can be replayed later.

```bash
./lab scenario ot3-insider                         # attacker on the field net
./lab attack 04_replay.py --count 5 --iface eth1   # capture 5 write commands
./lab attack 04_replay.py --count 5 --replay --delay 2 --iface eth1
```

It sniffs Modbus write packets (FC5/FC6/FC16), then re-sends them. The PLC
accepts the replayed bytes as genuine. Restore with `./lab scenario default`.

Teaching point: without authentication or anti-replay, a captured "stop pump" or
"set speed" command is a reusable weapon. Maps to MITRE ATT&CK for ICS
**T0831 Manipulation of Control** / **T0856 Spoof Reporting Message**.
