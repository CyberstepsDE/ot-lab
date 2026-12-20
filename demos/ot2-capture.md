# OT 2 — Capture HMI↔PLC traffic and read it in Wireshark

**Goal:** sniff the live Modbus between the control room and the PLC, then find
the pump-speed register in the packets.

```bash
./lab capture field 30      # 30s pcap of all traffic to/from PLC 1 -> ./captures/
```

`./lab capture <field|control|dmz|it> [seconds]` runs tcpdump **inside a device's
network namespace** (field → PLC 1), so it catches the unicast Modbus a plain
sniffer on a switched bridge would miss. Open the pcap in Wireshark and filter
`tcp.port == 502`.

Every second the HMI (10.10.1.5) sends PLC 1 (10.10.1.10:502, unit 1) four
requests: Read Coils, Read Discrete Inputs, Read Holding Registers (start 10),
Read Input Registers (start 1).

![Modbus packet list](img/ot2-wireshark-packets.png)

**Find the pump speed:** in the FC 04 (Read Input Registers) response, Wireshark
shows **Register 10 = 50** — the pump-1 actual speed, the same 50 on the FUXA
PUMP1 SPEED gauge. Register 1 = 2758 (pressure in, mbar), 2 = 3208 (pressure
out), 3 = 35 (flow, L/s).

![FC04 register 10 = 50](img/ot2-wireshark-register.png)

Teaching point: Modbus is plaintext. `Statistics > Conversations` (IPv4 / TCP
tab) separates the steady HMI poller from the historian's periodic polls through
the firewall NAT. The capture is Linux cooked v2 (SLL2), so Wireshark's Ethernet
Conversations tab is empty — use the IPv4 or TCP tab.
