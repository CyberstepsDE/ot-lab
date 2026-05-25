# OT Security Lab

A Docker-based Operational Technology (OT) security lab simulating a water treatment plant. Three PLCs on three different protocols, a SCADA/HMI, and a pre-loaded attacker workstation.

**One command to start everything:**
```bash
docker compose up --build
```

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│  FUXA SCADA  http://localhost:1881                                   │
│  (connects to all 3 devices)                                        │
│                                                                     │
│    ┌──────────────┬──────────────┬──────────────┐                   │
│    │              │              │              │                   │
│  OpenPLC       Conpot          RTU          Simulator               │
│  Modbus TCP    S7comm          OPC-UA        (physics)              │
│  :502 :8080    :102 :502       :4840                                │
│  Pump Station  Chemical Dose   Sensors                              │
│                                                                     │
│  Attacker  192.168.10.100  (python3, scapy, snap7, tcpdump)         │
└─────────────────────────────────────────────────────────────────────┘
```

| Service | IP | Host Ports | Protocol | Role |
|---------|----|-----------|----|------|
| OpenPLC | 192.168.10.10 | `8080` (IDE), `5020`→502 | Modbus TCP | Pump Station PLC |
| Conpot | 192.168.10.20 | `10102`→102, `5021`→502 | S7comm + Modbus | Chemical Dosing |
| RTU | 192.168.10.30 | `4840` | OPC-UA | Remote Sensors |
| FUXA | 192.168.10.40 | `1881` | HTTP | SCADA / HMI |
| Simulator | 192.168.10.50 | — | — | Physics Engine |
| Attacker | 192.168.10.100 | — | — | Attack Workstation |

---

## Prerequisites

- [Docker Desktop](https://www.docker.com/products/docker-desktop/) (or Docker Engine + Compose)
- [Wireshark](https://www.wireshark.org/) — for traffic analysis labs (installed on your host)
- ~4 GB free disk space
- ~4 GB RAM available

### Apple Silicon (M1/M2/M3)

OpenPLC and Conpot are amd64-only images. They run under Rosetta 2 emulation automatically. The first build takes **5–10 minutes** longer than on Intel. All other containers are native ARM64.

---

## Quick Start

```bash
# 1. Clone / download this repo
git clone <repo-url>
cd OT-Lab

# 2. Start everything (builds images on first run)
docker compose up --build

# 3. Wait ~3 minutes for OpenPLC to compile and start
#    Watch progress:
docker compose logs -f openplc

# 4. Open FUXA SCADA
open http://localhost:1881

# 5. Open OpenPLC Web IDE
open http://localhost:8080
# Login: openplc / openplc

# 6. Enter the attacker shell
docker exec -it ot-attacker bash
```

---

## FUXA SCADA Setup (first run)

FUXA starts empty. Connect it to the PLCs:

1. Open http://localhost:1881
2. Click **Edit** (pencil icon) → **Connections**
3. Add **Modbus TCP** device:
   - Name: `Pump Station PLC`
   - Address: `192.168.10.10`  Port: `502`  SlaveID: `1`
4. Add tags for HR0–HR9 (see Modbus register map below)
5. Create a gauge/indicator view and add the tags

Or simply use the OpenPLC Web IDE (http://localhost:8080) for live register monitoring.

---

## Modbus Register Map (OpenPLC — Pump Station)

| Register | Name | Direction | Description |
|----------|------|-----------|-------------|
| HR0 | `tank_level` | Simulator → PLC | 0–1000 = 0.0–100.0% |
| HR1 | `inlet_flow` | Simulator → PLC | L/min |
| HR2 | `pump_1_cmd` | PLC → | 0/1 — main pump |
| HR3 | `pump_2_cmd` | PLC → | 0/1 — backup pump |
| HR4 | `alarm_high` | PLC → | 1 = level > 90% |
| HR5 | `alarm_low` | PLC → | 1 = level < 10% |
| HR6 | `setpoint_high` | Writable | Default 800 |
| HR7 | `setpoint_low` | Writable | Default 200 |
| HR8 | `emergency_stop` | Writable | Write 1 to stop pumps |
| HR9 | `scan_counter` | PLC → | Increments each scan |

---

## Lab Guide

See [`labs/README.md`](labs/README.md) for the full 7-lab exercise guide.

| Lab | Attack | Protocol |
|-----|--------|----------|
| [Lab 1](labs/lab1_recon.md) | Network reconnaissance | All |
| [Lab 2](labs/lab2_modbus.md) | Modbus command injection | Modbus TCP |
| [Lab 3](labs/lab3_s7.md) | Siemens S7 fingerprinting | S7comm |
| [Lab 4](labs/lab4_opcua.md) | OPC-UA anonymous access | OPC-UA |
| [Lab 5](labs/lab5_openplc.md) | PLC logic manipulation | HTTP + Modbus |
| [Lab 6](labs/lab6_dos.md) | Denial of service | Modbus TCP |
| [Lab 7](labs/lab7_mitm.md) | ARP man-in-the-middle | ARP + Modbus |

---

## Traffic Capture → Wireshark

```bash
# Inside attacker container
tcpdump -i eth0 -w /tmp/capture.pcap

# Copy to host (run from your machine)
docker cp ot-attacker:/tmp/capture.pcap .

# Open in Wireshark, useful filters:
#   modbus
#   s7comm
#   opcua
#   arp
```

---

## Useful Commands

```bash
# Container status
docker compose ps

# Follow OpenPLC startup logs
docker compose logs -f openplc

# Enter attacker shell
docker exec -it ot-attacker bash

# Restart a single service
docker compose restart openplc

# Full reset (removes all data)
docker compose down -v && docker compose up --build

# Quick Modbus check from host (requires pymodbus)
python3 -c "
from pymodbus.client import ModbusTcpClient
c = ModbusTcpClient('localhost', port=5020)
c.connect()
r = c.read_holding_registers(0, 10, slave=1)
print(r.registers)
"
```

---

## Troubleshooting

**OpenPLC doesn't start / program not loaded:**
```bash
docker compose logs openplc | tail -30
# If web IDE is up (port 8080), upload pump_station.st manually:
# Settings → Programs → Upload → select openplc/programs/pump_station.st
# Then: Compile → Start PLC
```

**Conpot exits immediately:**
```bash
docker compose logs conpot
# Try: docker compose restart conpot
```

**Attacker can't connect to PLC:**
```bash
# Check PLC is healthy
docker compose ps
# Test connectivity from attacker
docker exec ot-attacker ping -c 2 192.168.10.10
```

**Apple Silicon: slow build (OpenPLC/Conpot):**
This is expected — amd64 images run under Rosetta 2 emulation.
First `docker compose up --build` can take 10–15 minutes. Subsequent starts are fast.

**Port conflict on host:**
If ports 8080, 1881, or 4840 are in use, edit `docker-compose.yml` and change the host-side port mapping (left side of `:`).

---

## License

This lab is for **educational and authorised security research purposes only**.
All attacks demonstrated are against isolated lab containers.
