# OT 2 — Asset inventory: find devices and versions

**Goal:** build the asset inventory, the first step of OT security.

```bash
./lab attack 07_inventory.py     # sweeps the field net, fingerprints each device
```

Finds, with vendor + firmware where it can:

```
10.10.1.10  [Modbus,S7comm,OpenPLC-web]   OpenPLC pump PLC
10.10.1.11  [Modbus]   Aquavia AQ-RTU-200 fw 1.4.2   (reservoir RTU)
10.10.1.20  [S7comm]   6ES7 212-1AE40-0XB0           (Siemens S7-1200)
10.10.1.21  [Modbus]   Janitza UMG 604 fw 2.1        (energy meter)
10.10.1.22  [OPC UA]   anonymous, NoSecurity
10.10.1.23  [HTTP]     AXIS P1375 camera fw 10.12.114
10.10.1.24  [HTTP]     APC Smart-UPS fw ...
```

Next exercise: map each vendor+firmware to CISA ICS / CVE advisories, then decide
patch / wait / compensate. Students extend the scanner (more protocols, CVE lookup).
