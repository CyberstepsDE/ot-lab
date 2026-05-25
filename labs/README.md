# OT Security Lab — Exercise Guide

## Environment

| Service | URL / Address | Auth |
|---------|--------------|------|
| OpenPLC Web IDE | http://localhost:8080 | `openplc` / `openplc` |
| FUXA SCADA | http://localhost:1881 | none |
| OpenPLC Modbus TCP | `plc:502` (inside Docker) / `localhost:5020` (host) | none |
| Conpot S7comm | `conpot:102` / `localhost:10102` | none |
| Conpot Modbus | `conpot:502` / `localhost:5021` | none |
| OPC-UA RTU | `opc.tcp://rtu:4840` / `opc.tcp://localhost:4840` | none |

## Quick Start

```bash
# Start everything
docker compose up --build

# Enter attacker shell (do this in a separate terminal)
docker exec -it ot-attacker bash

# From inside the attacker shell, run labs:
python3 scripts/00_scan.py
```

## Capture Traffic → Wireshark

```bash
# In attacker container
tcpdump -i eth0 -w /tmp/cap.pcap &

# ... run your attack ...

kill %1                   # stop capture

# From your HOST machine
docker cp ot-attacker:/tmp/cap.pcap .
# Open cap.pcap in Wireshark
# Filter: modbus  or  s7comm  or  opcua
```

## Lab Index

| # | Lab | Attack Type | Protocol | Difficulty |
|---|-----|-------------|----------|------------|
| [1](lab1_recon.md) | Network Reconnaissance | Passive | All | ⭐ |
| [2](lab2_modbus.md) | Modbus Exploitation | Active | Modbus TCP | ⭐⭐ |
| [3](lab3_s7.md) | Siemens S7 Recon | Passive/Active | S7comm | ⭐⭐ |
| [4](lab4_opcua.md) | OPC-UA Anonymous Access | Active | OPC-UA | ⭐⭐ |
| [5](lab5_openplc.md) | PLC Logic Manipulation | Active | HTTP + Modbus | ⭐⭐⭐ |
| [6](lab6_dos.md) | Denial of Service | Active | Modbus TCP | ⭐⭐ |
| [7](lab7_mitm.md) | Man-in-the-Middle | Active | ARP + Modbus | ⭐⭐⭐ |

Solutions: [solutions/](solutions/)
