# OT 4 — Stuxnet-style: HMI shows normal, the pump runs hot

**Goal:** a tampered PLC program that forges the values it reports.

```bash
./lab scenario stuxnet
```

The program forces pump 1 to run at 95 % internally but writes a calm 50 % and
safe pressure to the input registers the HMI reads. The control room sees a
normal pump; the only "tell" is the motor temperature climbing toward 90 °C.

```bash
./lab attack 01_recon.py     # speed reads 50, but temp keeps rising
```

Restore: `./lab scenario default`. Links to OT 6 (how plants detect a changed
program: backups, hashes, comparing running vs approved logic).
