# OT Security Lab

A modular Docker-based Operational Technology (OT) security lab. Start with a fully-wired pump station (OpenPLC + FUXA SCADA), then layer on additional labs and security overlays.

![FUXA Dashboard](screenshots/fuxa-dashboard.png)

---

## Quick Start — Pump Station Lab

```bash
cd labs/pump-station
docker compose up --build
```

Wait ~60 seconds, then open **http://localhost:1881** — the FUXA SCADA dashboard loads immediately, no configuration required.

| Service | IP | Exposed | Role |
|---|---|---|---|
| pump-plc | 192.168.2.10 | 8080 (IDE) | OpenPLC — pump station logic |
| pump-hmi | 192.168.2.20 | **1881** (SCADA) | FUXA dashboard |
| pump-attacker | 192.168.2.50 | — | Attack workstation |

---

## Attack Scripts

From the attacker container (`docker exec -it pump-attacker bash`):

| Script | What it does | MITRE ICS |
|---|---|---|
| `scripts/01_recon.py` | Read all registers — no auth required | T0840 |
| `scripts/02_stop_pumps.py` | Write coils to stop pump(s) | T0855 |
| `scripts/03_overspeed.py` | Write speed setpoint to 9999 RPM | T0855 |
| `scripts/04_replay.py` | Sniff + replay Modbus write packets | T0843 |
| `scripts/05_mitm.py` | ARP spoof HMI↔PLC, tamper speed writes | T0830 |
| `scripts/06_dos.py` | Raw socket flood to saturate PLC | T0814 |

```bash
# Quick recon
python3 scripts/01_recon.py --live

# Stop pump 1, watch SCADA react
python3 scripts/02_stop_pumps.py --pump 1

# Restore normal operation
python3 scripts/02_stop_pumps.py --pump 1 --restore
```

---

## Register Map (Pump Station)

| Type | Modbus addr | PLC var | Name |
|---|---|---|---|
| Coil | 1 | %QX0.0 | pump1_start |
| Coil | 9 | %QX1.0 | pump2_start |
| HR | 10 | %QW10 | pump1_speed_in |
| HR | 20 | %QW20 | pump2_speed_in |
| DI | 1 | %IX0.0 | pump1_work (readback) |
| IR | 1 | %IW1 | pressure_in (kPa) |
| IR | 2 | %IW2 | pressure_out (kPa) |
| IR | 3 | %IW3 | flow_rate_in (m³/h) |
| IR | 4 | %IW4 | temperature_in (°C) |
| IR | 10 | %IW10 | pump1_speed_out (RPM) |

---

## Repo Layout

```
OT-Lab/
├── labs/
│   └── pump-station/       # Phase 1 — Pump station with Modbus TCP
│       ├── docker-compose.yml
│       ├── plc/            # OpenPLC image (LabShock base + pump program)
│       └── hmi/            # FUXA SCADA image (pre-configured dashboard)
├── attacker/               # Shared attacker image + all attack scripts
│   ├── Dockerfile
│   └── scripts/
│       ├── 01_recon.py
│       ├── 02_stop_pumps.py
│       ├── 03_overspeed.py
│       ├── 04_replay.py     # Packet replay
│       ├── 05_mitm.py       # ARP MITM
│       └── 06_dos.py
├── overlays/
│   ├── ids/                # Zeek/Suricata IDS (stub)
│   ├── elk/                # ELK stack for log analysis (stub)
│   └── splunk/             # Splunk (stub)
├── legacy/                 # v1 flat layout (archived)
├── screenshots/
├── PLAN.md                 # Full roadmap: Phases 1–5
└── GUIDE.md
```

---

## Roadmap

See [`PLAN.md`](PLAN.md) for the full expansion plan.

| Phase | What | Status |
|---|---|---|
| 1 | Pump station — Modbus TCP, 6 attack scripts, FUXA HMI | ✅ **Done** |
| 2 | Water treatment — add S7comm (Conpot), OPC-UA RTU | 🔜 |
| 3 | Security overlays — IDS, ELK, Splunk | 🔜 |
| 4 | CTF challenges — flags inside PLC memory | 🔜 |
| 5 | Secure variant — VPN, PKI, allowlisting | 🔜 |

---

## Requirements

- Docker Desktop (or Docker Engine + Compose v2)
- ~4 GB RAM, ~6 GB disk
- **Apple Silicon**: `pump-plc` and `pump-hmi` are amd64 images — they run under Rosetta automatically; first build is 5–10 min slower.

---

## Troubleshooting

**PLC not responding:**
```bash
docker exec pump-attacker python3 scripts/01_recon.py
# If "Cannot connect": check pump-plc is Up
docker logs pump-plc | tail -20
```

**FUXA shows no data:**
```bash
# Verify PLC is reachable from HMI container
docker exec pump-hmi ping -c 2 192.168.2.10
# Restart HMI to reconnect
docker restart pump-hmi
```

**Port 1881 in use:**
Edit `labs/pump-station/docker-compose.yml`, change `"1881:1881"` to e.g. `"1882:1881"`.

---

## License

Educational and authorised security research only.
All attacks target isolated Docker containers.
