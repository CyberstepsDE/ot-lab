# OT-Lab — Modular ICS/OT Security Lab

## Vision

A self-contained, Docker-based ICS/OT security training platform where each industrial scenario (pump station, water treatment, substation, etc.) is an independent lab under `labs/`. Labs share a common attacker image and optional monitoring overlays. No cloud dependencies — runs entirely on a single laptop.

---

## Repository Structure

```
OT-Lab/
├── attacker/                  # Shared Kali attacker image + scripts
│   ├── Dockerfile
│   └── scripts/
│       ├── 01_recon.py
│       ├── 02_stop_pumps.py
│       ├── 03_overspeed.py
│       ├── 04_replay.py
│       ├── 05_mitm.py
│       └── 06_dos.py
│
├── labs/                      # One directory per scenario
│   └── pump-station/          # Phase 1: Oil & Gas Pump Station
│       ├── docker-compose.yml
│       ├── plc/
│       │   ├── Dockerfile
│       │   ├── entrypoint.sh
│       │   └── appdata/
│       │       ├── openplc.db
│       │       ├── active_program
│       │       └── st_files/
│       │           └── 152800.st
│       └── hmi/
│           ├── Dockerfile
│           ├── entrypoint.sh
│           └── appdata/
│               ├── project.fuxap.db
│               └── mysettings.json
│
├── overlays/                  # Optional monitoring stacks
│   ├── ids/                   # Suricata IDS overlay
│   ├── elk/                   # Elasticsearch + Kibana overlay
│   └── splunk/                # Splunk overlay
│
├── legacy/                    # v1 flat-structure lab (deprecated)
│   ├── README.md
│   ├── docker-compose.yml
│   ├── openplc/
│   ├── simulator/
│   └── rtu/
│
└── PLAN.md
```

---

## Network Topology (Pump Station)

```
┌─────────────────────────────────────────────────────────────┐
│                      ot_network  192.168.2.0/24             │
│                                                             │
│   ┌──────────────────┐         ┌──────────────────────┐    │
│   │  pump-plc        │ Modbus  │  pump-hmi            │    │
│   │  192.168.2.10    │◄───────►│  192.168.2.20        │    │
│   │  OpenPLC :502    │  TCP    │  FUXA SCADA          │    │
│   │  Web UI  :8080   │         │  Port 1881 → host    │    │
│   └──────────────────┘         └──────────┬───────────┘    │
│                                           │                 │
│   ┌──────────────────┐                    │ scada_network   │
│   │  pump-attacker   │         192.168.3.0/24              │
│   │  192.168.2.50    │                    │                 │
│   │  Kali Linux      │         ┌──────────┴───────────┐    │
│   └──────────────────┘         │  scada_network       │    │
│          │                     │  192.168.3.20 (hmi)  │    │
│   attacker_network             └──────────────────────┘    │
│   192.168.5.0/24                                           │
└─────────────────────────────────────────────────────────────┘
```

---

## Phase Roadmap

| Phase | Status      | Lab                        | Protocols           | Attack Scripts            |
|-------|-------------|----------------------------|---------------------|---------------------------|
| 1     | Done        | Oil & Gas Pump Station     | Modbus TCP          | 01–06 (recon → DoS)       |
| 2     | Planned     | Water Treatment Plant      | Modbus TCP + DNP3   | Chlorine dosing tampering |
| 3     | Planned     | Electric Substation        | IEC 61850 / Modbus  | Relay misoperation        |
| 4     | Planned     | Building Automation (BMS)  | BACnet / Modbus     | HVAC setpoint attack      |
| 5     | Planned     | Oil Refinery (RTU network) | Modbus RTU via TCP  | Multi-RTU cascade attack  |
| 6     | Planned     | Gas Pipeline SCADA         | DNP3 over TCP       | Compressor station DoS    |
| 7     | Planned     | Smart Grid AMI             | DLMS/COSEM          | Meter manipulation        |

---

## Pump Station Register Map

All registers are accessed on Modbus TCP Unit ID 1 at `192.168.2.10:502`.

### Coils (Read/Write) — FC01 read, FC05 write

| Address | PLC Variable    | Type | Default | Description              |
|---------|-----------------|------|---------|--------------------------|
| 0       | pump1_start     | BOOL | TRUE    | Start/stop pump 1        |
| 8       | pump2_start     | BOOL | FALSE   | Start/stop pump 2        |

### Discrete Inputs (Read-only) — FC02

| Address | PLC Variable    | Description                      |
|---------|-----------------|----------------------------------|
| 0       | pump1_work      | Pump 1 running feedback          |
| 1       | pump1_valve1    | Pump 1 inlet valve state         |
| 2       | pump1_valve2    | Pump 1 outlet valve state        |
| 3       | pump1_valve3    | Pump 1 bypass valve state        |
| 8       | pump2_work      | Pump 2 running feedback          |
| 9       | pump2_valve1    | Pump 2 inlet valve state         |
| 10      | pump2_valve2    | Pump 2 outlet valve state        |
| 11      | pump2_valve3    | Pump 2 bypass valve state        |

### Input Registers (Read-only) — FC04

| Address | PLC Variable      | Unit  | Description               |
|---------|-------------------|-------|---------------------------|
| 1       | pressure_in       | kPa   | Inlet pressure            |
| 2       | pressure_out      | kPa   | Outlet pressure           |
| 3       | flow_rate_in      | m³/h  | Inlet flow rate           |
| 4       | flow_rate_out     | m³/h  | Outlet flow rate          |
| 5       | temp_in           | °C    | Inlet temperature         |
| 6       | temp_out          | °C    | Outlet temperature        |
| 10      | pump1_speed_out   | %     | Pump 1 actual speed       |
| 11      | pump1_temp        | °C    | Pump 1 bearing temp       |
| 12      | pump1_pressure    | kPa   | Pump 1 discharge pressure |
| 20      | pump2_speed_out   | %     | Pump 2 actual speed       |
| 21      | pump2_temp        | °C    | Pump 2 bearing temp       |
| 22      | pump2_pressure    | kPa   | Pump 2 discharge pressure |

### Holding Registers (Read/Write) — FC03 read, FC06/FC16 write

| Address | PLC Variable      | Unit  | Default | Description              |
|---------|-------------------|-------|---------|--------------------------|
| 10      | pump1_speed_in    | %     | 50      | Pump 1 speed setpoint    |
| 20      | pump2_speed_in    | %     | 50      | Pump 2 speed setpoint    |

> **Note:** OpenPLC %MW memory registers start at Modbus HR offset 1024 (not 0). The pump variables above use %QW/%IW which map directly at low addresses.

---

## Attack Scripts

| Script              | Attack Type         | Target Registers          | MITRE ATT&CK for ICS         |
|---------------------|---------------------|---------------------------|-------------------------------|
| 01_recon.py         | Reconnaissance      | All (read-only)           | T0840 — Network Connection Enumeration |
| 02_stop_pumps.py    | Emergency Stop      | Coil[0], Coil[8]          | T0816 — Device Restart/Shutdown |
| 03_overspeed.py     | Parameter Tampering | HR[10], HR[20]            | T0831 — Manipulation of Control |
| 04_replay.py        | Capture & Replay    | Any write (sniffed)       | T0830 — Man in the Middle     |
| 05_mitm.py          | ARP Spoof + MitM    | HR[10], HR[20] (tamper)   | T0830 — Man in the Middle     |
| 06_dos.py           | Denial of Service   | Port 502 flood            | T0814 — Denial of Service     |

### MITRE ATT&CK for ICS References

- **T0840** — Network Connection Enumeration: Adversaries enumerate network connections to map OT devices
- **T0816** — Device Restart/Shutdown: Adversaries send commands to stop or restart field devices
- **T0831** — Manipulation of Control: Adversaries manipulate process setpoints to cause physical damage
- **T0830** — Man in the Middle: Adversaries intercept and optionally modify communications
- **T0814** — Denial of Service: Adversaries flood OT devices to prevent legitimate communications

---

## How to Add a New Lab

Adding a new scenario requires only two things:

1. **Create the lab directory** under `labs/<lab-name>/` with:
   - `docker-compose.yml` — defines networks, PLC, HMI, and attacker services
   - `plc/` — Dockerfile + appdata (PLC program, database)
   - `hmi/` — Dockerfile + appdata (SCADA project, settings)

2. **Update attacker scripts** to use the new PLC IP and register map, or add new scripts to `attacker/scripts/`.

The `attacker/` Dockerfile is shared across all labs — the `docker-compose.yml` in each lab references `../../attacker` as the build context.

```bash
# Example: spin up a new lab
cd labs/water-treatment
docker compose up --build -d
docker exec -it water-attacker bash
PLC_IP=192.168.2.10 python3 scripts/01_recon.py
```

---

## Lab Inventory (LabShock Scenarios)

The following LabShock scenario IDs are available for building future lab phases:

| # | Scenario Name                 | Protocols                | Key Devices              |
|---|-------------------------------|--------------------------|--------------------------|
| 1 | Oil & Gas Pump Station        | Modbus TCP               | OpenPLC, FUXA SCADA      |
| 2 | Water Treatment Plant         | Modbus TCP               | OpenPLC, FUXA SCADA      |
| 3 | Electric Substation           | IEC 61850, Modbus        | OpenPLC, FUXA SCADA      |
| 4 | Building Automation (BMS)     | BACnet, Modbus           | OpenPLC, FUXA SCADA      |
| 5 | Oil Refinery RTU Network      | Modbus RTU/TCP           | Multi-RTU, FUXA SCADA    |
| 6 | Gas Pipeline SCADA            | DNP3 over TCP            | OpenPLC, FUXA SCADA      |
| 7 | Smart Grid AMI                | DLMS/COSEM               | OpenPLC, FUXA SCADA      |
| 8 | Nuclear Plant Coolant         | Modbus TCP               | OpenPLC, FUXA SCADA      |
| 9 | Rail Signalling               | Modbus TCP               | OpenPLC, FUXA SCADA      |
| 10| Chemical Reactor              | Modbus TCP               | OpenPLC, FUXA SCADA      |
| 11| Port Crane Control            | Modbus TCP               | OpenPLC, FUXA SCADA      |
| 12| Food & Beverage Processing    | Modbus TCP               | OpenPLC, FUXA SCADA      |
| 13| Pharmaceutical Batch Control  | Modbus TCP               | OpenPLC, FUXA SCADA      |

---

## Quick Start

```bash
# Clone and enter the repo
cd /Users/romandvorkin/git/OT-Lab

# Start Phase 1 — Pump Station
cd labs/pump-station
docker compose up --build -d

# Wait ~30s for PLC to compile program, then open FUXA dashboard
open http://localhost:1881

# Drop into the attacker container
docker exec -it pump-attacker bash

# Inside attacker: run recon
python3 scripts/01_recon.py

# Live dashboard view
python3 scripts/01_recon.py --live

# Emergency stop attack
python3 scripts/02_stop_pumps.py

# Restore pumps
python3 scripts/02_stop_pumps.py --restore

# Overspeed attack
python3 scripts/03_overspeed.py --speed 9999

# DoS (20 threads, 20 seconds)
python3 scripts/06_dos.py --threads 20 --duration 20
```

---

## Monitoring Overlays

Optional overlays in `overlays/` can be composed on top of any lab for defensive exercises:

| Overlay  | Tool               | Purpose                              |
|----------|--------------------|--------------------------------------|
| ids/     | Suricata           | IDS rules for Modbus anomaly detection |
| elk/     | Elasticsearch+Kibana | Log aggregation and SIEM dashboards |
| splunk/  | Splunk Free        | Alternative SIEM for Splunk training  |

See `overlays/<name>/README.md` for usage instructions.
