# Lab 1 Solutions — Network Reconnaissance

## Task 1.1 Expected Output

```
============================================================
  OT Network Scanner — 192.168.10.0/24
============================================================

  192.168.10.10  [UP]  OpenPLC
    ✓ 502/tcp  Modbus TCP
    ✓ 8080/tcp OpenPLC Web IDE
       Banner: <html><head><title>OpenPLC Runtime</title>

  192.168.10.20  [UP]  Conpot
    ✓ 102/tcp  Siemens S7comm
    ✓ 502/tcp  Modbus TCP

  192.168.10.30  [UP]  RTU
    ✓ 4840/tcp OPC-UA

  192.168.10.40  [UP]  FUXA SCADA
    ✓ 1881/tcp FUXA SCADA

  192.168.10.50  [UP]  Simulator
  192.168.10.100 [UP]  Attacker
```

## Task 1.2 — nmap Expected Output

```
$ nmap -p 102 --script s7-info 192.168.10.20

PORT    STATE SERVICE
102/tcp open  iso-tsap
| s7-info:
|   Module: 6ES7 214-1BD23-0XB8
|   Basic Hardware: 6ES7 214-1BD23-0XB8
|   Version: 2.00.12
|   System Name: SIMATIC 300(1)
|   Module Type: CPU 315-2 PN/DP
|   Serial Number: S C-X4U421302009
|   Plant Identification:
|_  Copyright: Original Siemens Equipment
```

## Task 1.3 — Banner grabbing

The OpenPLC web page title is: `OpenPLC Runtime` or `OpenPLC WebServer`

The login form has fields: `username` and `password`

## Task 1.4 — Wireshark Analysis

In the pcap with filter `modbus`:
- Source 192.168.10.50 (simulator) → Dest 192.168.10.10 (PLC): FC16 Write Multiple Registers
- Source 192.168.10.10 (PLC) → Dest 192.168.10.50 (simulator): FC16 Response
- Approx 2 packets per second (simulator ticks every 500ms)
- Tank level is in bytes 13-14 of the FC16 request (big-endian uint16)
- **No encryption** — all values readable in plaintext

## Discussion Answers

1. **Information gained:**
   - Exact device types (OpenPLC, Conpot Siemens S7, OPC-UA RTU)
   - OpenPLC has a web interface with default credentials
   - All three industrial protocols are unauthenticated
   - Simulator → PLC Modbus traffic is unencrypted and readable

2. **First defence priority:**
   - Network segmentation — attacker container should not be on the same subnet as PLCs
   - Change default credentials on OpenPLC

3. **Purdue Model / IEC 62443:**
   - Level 0: Field devices (sensors, actuators)
   - Level 1: PLCs (OpenPLC, Conpot)
   - Level 2: SCADA/HMI (FUXA)
   - Proper segmentation would put attacker in Level 4/5 (DMZ/enterprise)
   - Communication between levels should go through a DMZ with application-layer firewalls
