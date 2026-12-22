# OT 7 — Read the attacks: run each attack and see it in the logs

**Goal:** replay every attack from OT 3 and OT 6 with the Suricata + Zeek sensors
watching, and learn to recognise each one in the alerts and logs. This is the
SOC analyst's view of the attacks you already ran as the attacker.

Verified 2026-12-21 on arm64 / Colima. Each attack below was run and read
individually (not as one combined run).

## Setup

```bash
./lab scenario ot7-monitor      # Suricata + Zeek on; plant unchanged
./lab alerts clear              # start from an empty alert log
```

`./lab replay <attack>` re-runs an attack for you (lab only). Read the result in
three places:
- `./lab alerts` — Suricata signature alerts (fast.log)
- `./lab zeek aquavia` — every Modbus request with its register and value
- `./lab zeek conn` / `modbus` / `http` / `notice` — connections, raw Modbus,
  PLC web, Zeek notices

The sensors sniff the **field bridge** from the Docker host (like a SPAN port),
so they see HMI↔PLC traffic directly — see
[ot3-suricata.md](ot3-suricata.md) for how. The HMI (10.10.1.5) is the only host
allowed to write; the rules allow-list it. Traffic routed in from IT/DMZ arrives
on the field with the firewall's NAT source **10.10.1.2**.

## stop — pump start/stop (FC5 coil)

```bash
./lab replay stop               # 02_stop_pumps.py --pump 1: coil 0 OFF, back ON after 10 s
./lab alerts
```

```
[1:9000101:1] AQUAVIA OT rogue Modbus write to COILS (FC5/FC15) - pump start/stop not from HMI  {TCP} 10.10.1.2:... -> 10.10.1.10:502
```

Zeek names the exact coil and value:

```bash
./lab zeek aquavia
# 10.10.1.2 -> 10.10.1.10 WRITE_SINGLE_COIL addr=0 qty=1 values=0
```

## overspeed — setpoint over 100 % (FC6 holding register)

```bash
./lab replay overspeed          # 03_overspeed.py --pump 1 --speed 9999, then restore 50
./lab alerts
```

```
[1:9000102:1] AQUAVIA OT rogue Modbus write to HOLDING registers (FC6/FC16) - setpoint change not from HMI  {TCP} 10.10.1.2:... -> 10.10.1.10:502
[1:9000111:1] AQUAVIA OT pump 1 speed setpoint > 100% (overspeed)                                           {TCP} 10.10.1.2:... -> 10.10.1.10:502
```

Two alerts: one because the write is not from the HMI (9000102), one because the
value is out of range whoever sends it (9000111).

## replay — a recorded command re-sent

```bash
./lab replay replay
```

The operator (HMI) sets pump 1 to 70 % and back to 50 %; the sensor records the
70 % frame; the attacker re-sends it byte-for-byte from IT. Real run:

```
operator: HR10 := 70 -> OK
operator: HR10 := 50 -> OK
recorded (captures/replay-recording-*.pcap): 0001000000060106000a0046
attacker: replay #1 00 01 00 00 00 06 01 06 00 0a 00 46 -> PLC answered 00 01 00 00 00 06 01 06 00 0a 00 46
PLC1 HR10 is now 70 (nobody in the control room asked for that)
```

The replayed bytes are identical to the operator's, so **content** cannot tell
them apart — but the **source** can. Zeek shows the same write, value 70, first
from the HMI then from the attacker:

```bash
./lab zeek aquavia
# 10.10.1.5 -> 10.10.1.10 WRITE_SINGLE_REGISTER addr=10 qty=1 values=70   (operator)
# 10.10.1.2 -> 10.10.1.10 WRITE_SINGLE_REGISTER addr=10 qty=1 values=70   (replay)
```

## recon — reading everything + device fingerprinting

```bash
./lab replay recon              # 01_recon.py reads all registers, then nmap FC17/FC43
./lab alerts
```

```
[1:9000122:1] AQUAVIA OT Modbus report server ID (FC17) - fingerprinting        {TCP} 10.10.1.2:... -> 10.10.1.10:502
[1:9000121:1] AQUAVIA OT Modbus device identification request (FC43) - fingerprinting  {TCP} 10.10.1.2:... -> 10.10.1.10:502
```

The plain register reads raise nothing (reads are normal); the fingerprinting
requests (FC17/FC43), which the HMI never sends, do.

## upload — a new program through the OpenPLC web IDE (OT 6 attack, over the network)

```bash
./lab replay upload             # 09_program_upload.py: login openplc/openplc, upload + run a program
./lab alerts
```

```
[1:9000152:1] AQUAVIA OT login to PLC web IDE with default credentials (openplc)                 {TCP} 10.10.4.100:... -> 10.10.1.10:8080
[1:9000151:1] AQUAVIA OT PLC program upload (OpenPLC web) not from the engineering workstation    {TCP} 10.10.4.100:... -> 10.10.1.10:8080
```

Note the source is the attacker's real IT address **10.10.4.100** — the sensor
also watches the IT/DMZ legs for port 8080, so the program upload is caught with
its true origin, not the NAT address. Zeek records it as a notice and in
http.log:

```bash
./lab zeek notice
# Aquavia::PLC_Program_Upload: PLC program upload to 10.10.1.10 from 10.10.1.2
./lab zeek http
# 10.10.1.2 -> 10.10.1.10:8080 POST /upload-program 200
```

After this attack PLC 1 runs the attacker's program — confirm with the OT 6
integrity check: `./lab program hash` → MISMATCH. Restore: `./lab scenario default`.

## mitm — the one the Modbus rules miss

```bash
./lab replay mitm               # attacker on the field net, ARP MITM, rewrites a write to 9999
./lab alerts
```

Real run — the operator types 60 %, the MITM rewrites it to 9999 on the wire:

```
operator: HR10 := 60 -> OK
PLC1 HR10 is now 9999  (operator typed 60)
mitm:   [TAMPER] pump speed (FC6) HR10: 60 -> 9999
```

`./lab alerts` shows **nothing new from the attacker**: the write's source is
the HMI's own address (the attacker only edits bytes in transit), and Suricata's
Modbus parser keeps the first copy of the frame it saw (the operator's 60), so
the over-100 % rule does not fire either. Catching this needs a different signal
(a routed TTL, or watching the physical consequence) — that is the hard exercise
in [ot7-detect.md](ot7-detect.md).

```bash
./lab scenario default          # clean plant, sensors off
```

## Run them all

`./lab replay all` runs recon, stop, overspeed, replay, upload, mitm in order
(the upload leaves a tampered program; `./lab scenario default` restores it).

Next: [ot7-detect.md](ot7-detect.md) — write your own detection rules, including
one for the MITM and one for the OT 6 logic bomb that sends nothing on the wire.
