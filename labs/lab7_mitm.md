# Lab 7 — Man-in-the-Middle (ARP Spoofing)

**Difficulty:** ⭐⭐⭐  
**Time:** 35 minutes  
**Tools:** `07_mitm.py`, `tcpdump`, Wireshark

---

## Objectives

1. Position the attacker between the process simulator and OpenPLC using ARP spoofing
2. Intercept and decode live Modbus TCP traffic
3. Modify sensor data in-flight without either endpoint detecting the change
4. Capture and analyse a MitM session in Wireshark

---

## Background

**ARP (Address Resolution Protocol)** maps IP addresses to MAC addresses on a local network. It has no authentication — any host can send a gratuitous ARP reply claiming any IP→MAC mapping.

**ARP Spoofing:**
1. Attacker tells PLC: "Simulator's IP (10.50) is at my MAC"
2. Attacker tells Simulator: "PLC's IP (10.10) is at my MAC"
3. Both devices send their traffic to the attacker
4. Attacker forwards packets (with optional modification), acting as an invisible relay

OT networks are particularly vulnerable because:
- ARP operates at Layer 2 — all devices on the same VLAN are targets
- PLCs and RTUs rarely have ARP inspection enabled
- Unencrypted Modbus/S7 traffic is trivially readable once intercepted

**The attack in this lab:**
- Intercept Modbus FC16 packets (Write Multiple Registers) from Simulator → PLC
- Replace the HR0 (tank level) value with a fake high value (950)
- PLC believes tank is 95% full → stops pump
- Real tank drains uncontrolled → plant upset

---

## Prerequisites

```bash
docker exec -it ot-attacker bash
```

Verify both targets are reachable:
```bash
ping -c 2 192.168.10.10   # PLC
ping -c 2 192.168.10.50   # Simulator
```

---

## Tasks

### Task 7.1 — Record ARP Table Before Attack

```bash
# Check current ARP table
arp -n

# Or use ip
ip neigh show
```

Note the MAC addresses of the PLC and Simulator. These should reflect their real MACs.

---

### Task 7.2 — Passive Capture (Before MitM)

Start a capture:
```bash
tcpdump -i eth0 -w /tmp/before_mitm.pcap 'port 502' &
sleep 20
kill %1
tcpdump -r /tmp/before_mitm.pcap -n | head -20
```

**Questions:**
- Which IP is sending Modbus FC16 write packets to the PLC?
- What is the approximate frequency of writes? (one per simulator tick = 0.5s)

---

### Task 7.3 — Launch ARP MitM (Intercept Only)

```bash
python3 scripts/07_mitm.py
```

The script will:
1. Resolve MAC addresses via ARP
2. Enable IP forwarding (so traffic still flows)
3. Poison both ARP caches every 2 seconds
4. Print every Modbus packet it intercepts

Leave it running for 30 seconds. You should see FC3 (read) and FC16 (write) packets.

**Questions:**
- Are packets still reaching the PLC? (Check `python3 scripts/01_modbus_recon.py` in another terminal)
- Can you see the tank level values in the intercepted FC16 packets?
- What does IP forwarding do, and why is it required?

---

### Task 7.4 — Active MitM: Modify Sensor Data in Flight

Stop the previous script (Ctrl+C), then:

```bash
python3 scripts/07_mitm.py --modify
```

The `--modify` flag replaces HR0 write values with 950 (fake 95% full).

In another terminal, watch the PLC:
```bash
python3 scripts/01_modbus_recon.py --live
```

**Questions:**
- Does the PLC now see HR0=950 even though the simulator is writing the real value?
- Does the pump stop as a result?
- Is there any difference visible in the FUXA HMI compared to a normal sensor-spoof attack?

---

### Task 7.5 — Drop Writes Attack

Stop the previous script, then:

```bash
python3 scripts/07_mitm.py --drop-writes
```

This silently drops all Modbus write requests. The PLC receives no sensor updates.

**Questions:**
- What does the scan counter (HR9) do? Does it still increment?
- What value does HR0 (tank level) hold after writes are dropped?
- What does a PLC do when it stops receiving sensor data?

---

### Task 7.6 — Wireshark Analysis

```bash
# Capture a full MitM session
tcpdump -i eth0 -w /tmp/mitm_session.pcap &
python3 scripts/07_mitm.py --modify &
sleep 30
kill %1 %2

# Copy to host
# (run from host terminal)
docker cp ot-attacker:/tmp/mitm_session.pcap .
```

Open in Wireshark:
1. Filter: `modbus`
2. Follow TCP stream from simulator to PLC — what are the raw hex values for HR0?
3. Find a packet where the value was modified — compare with a legitimate packet
4. Can you spot the modification in the packet bytes?

---

### Task 7.7 — Verify ARP Restoration

After the attack script restores ARP:
```bash
arp -n
# MAC addresses should return to original values
```

---

## Discussion

1. **Detection:** What ARP-level detection would catch this attack?
   - Dynamic ARP Inspection (DAI) on managed switches
   - ARP watchdog tools (arpwatch, XArp)
   - Any of these deployed in typical OT networks?

2. **Encryption:** If Modbus were TLS-encrypted, would this MitM work?
   - The attacker would still intercept packets
   - But they would be ciphertext — can't read or modify

3. **802.1X port authentication:** How does this help against ARP spoofing?

4. **Compare attack difficulty:**
   - Lab 2 (direct Modbus write): trivial, just one pymodbus call
   - Lab 7 (MitM + modify): requires ARP control, IP forwarding, packet reassembly
   Why would an attacker choose MitM over direct write?

---

## Advanced Exercise

Modify `07_mitm.py` to:
- Only modify FC16 packets where the level value is below 300 (rising trend)
- Leave values above 300 unchanged
- This creates an asymmetric attack: PLC under-fills but never over-fills

This demonstrates **targeted** data manipulation rather than blunt spoofing.

---

See [solutions/lab7_solutions.md](solutions/lab7_solutions.md) for expected outputs.
