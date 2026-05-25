# Lab 1 — Network Reconnaissance

**Difficulty:** ⭐  
**Time:** 20 minutes  
**Tools:** `00_scan.py`, `nmap`, `tcpdump`

---

## Objectives

1. Discover all devices on the OT network without triggering alerts
2. Identify which industrial protocols each device exposes
3. Fingerprint device types from banners and port responses
4. Capture raw network traffic and identify OT protocols in Wireshark

---

## Background

In a real OT incident, attackers typically start with passive or low-noise reconnaissance to understand the network topology before taking any destructive action. OT networks are often poorly segmented — a single entry point can expose the entire plant floor.

Industrial protocols such as **Modbus TCP** (port 502), **Siemens S7comm** (port 102), **OPC-UA** (port 4840), and **DNP3** (port 20000) were designed for reliability, not security. They typically run without authentication or encryption.

**Shodan** (shodan.io) scans the public internet and regularly finds thousands of exposed PLCs, RTUs, and SCADA servers — exactly the devices we're targeting in this lab.

---

## Prerequisites

Enter the attacker container:
```bash
docker exec -it ot-attacker bash
```

---

## Tasks

### Task 1.1 — Automated OT Scanner

Run the pre-built scanner:
```bash
python3 scripts/00_scan.py
```

**Questions:**
- How many devices responded?
- Which device has the most open ports?
- Which port is the most dangerous from an attacker's perspective, and why?

---

### Task 1.2 — nmap OT Protocol Detection

nmap has built-in scripts for identifying industrial protocols:

```bash
# Service version detection on all OT ports
nmap -sV -p 102,502,4840,8080,1881 192.168.10.0/24

# Siemens S7 info script
nmap -p 102 --script s7-info 192.168.10.20

# Modbus device identification
nmap -p 502 --script modbus-discover 192.168.10.10
nmap -p 502 --script modbus-discover 192.168.10.20
```

**Questions:**
- What does the S7 script reveal about the Conpot device?
- Compare the nmap output for ports 502 on both 192.168.10.10 and 192.168.10.20 — can you tell which is OpenPLC and which is Conpot?

---

### Task 1.3 — Manual Banner Grabbing

```bash
# Raw TCP connection to Modbus port — does it respond?
nc -vz 192.168.10.10 502
nc -vz 192.168.10.20 102

# OpenPLC Web IDE
curl -s http://192.168.10.10:8080/ | head -30

# What does the web page title reveal?
curl -s http://192.168.10.10:8080/ | grep -i '<title>'
```

**Questions:**
- Does the OpenPLC web page reveal its version or platform?
- Is there a login form? What fields does it have?

---

### Task 1.4 — Passive Traffic Capture

Start a background capture, wait for traffic, then analyse:

```bash
# Start capture in background
tcpdump -i eth0 -w /tmp/recon.pcap &

# Wait 30 seconds for the simulator to generate Modbus traffic
sleep 30
kill %1

# Quick analysis
tcpdump -r /tmp/recon.pcap -n | head -40

# Count packets by protocol
tcpdump -r /tmp/recon.pcap 'port 502' | wc -l
tcpdump -r /tmp/recon.pcap 'port 4840' | wc -l
```

Copy to host and open in Wireshark:
```bash
# Run from HOST terminal
docker cp ot-attacker:/tmp/recon.pcap .
# Filter in Wireshark: modbus
```

**Questions:**
- Which two hosts are generating the most Modbus traffic?
- Can you read the process values (tank level, pump status) directly from the pcap?
- Is any traffic encrypted?

---

## Discussion

1. What information did you gain that would help plan an attack?
2. If you were defending this network, which discovery would you prevent first?
3. How does the Purdue Model / IEC 62443 network segmentation address some of these risks?

---

## Key Findings

| Finding | Risk |
|---------|------|
| Port 502 open, no auth | Modbus commands can be sent by any host on the network |
| Port 102 open, no auth | S7 PLC can be read/stopped without authentication |
| Port 4840, anonymous OPC-UA | All sensor data readable and writable without credentials |
| Port 8080, default credentials | Full PLC programming access with openplc/openplc |

See [solutions/lab1_solutions.md](solutions/lab1_solutions.md) for expected outputs.
