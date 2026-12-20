# OT 3 — Modbus denial of service (a safety problem)

**Goal:** show that flooding an unprotected PLC is a *safety* issue, not just an
availability one — the operator loses visibility and control.

```bash
./lab attack 06_dos.py --threads 20 --duration 20
```

Many threads flood PLC 1:502 with Modbus requests. While it runs, watch
`./lab status` and the HMI: the control room's polls slow or drop, so the
operator can no longer see or command the plant.

> Scoped to the lab PLC only, in the isolated sandbox. Keep `--duration` short.

Teaching point: in OT, "denial of service" means the operator is blind while the
physical process keeps running. Maps to MITRE ATT&CK for ICS **T0814 Denial of
Service**.
