# OT 3 — Modbus man-in-the-middle (the invisible attack)

**Goal:** sit between the HMI and the PLC, rewrite the operator's commands while
the HMI still shows what they typed.

```bash
./lab scenario ot3-insider       # puts the attacker on the field network
./lab attack 05_mitm.py --mode tamper --speed 9999
```

The script auto-detects the attacker's field NIC (the one on 10.10.1.0/24 —
eth0 or eth1 depending on Docker's attach order); override with `--iface` if
needed. ARP-spoofs the PLC and gateway, then uses NFQUEUE (kernel forwards, scapy
rewrites in flight). Change the pump speed on the HMI — every speed write is
silently rewritten to 9999 before it reaches the PLC:

```
[TAMPER] pump speed (FC6) HR10: 68 -> 9999
```

The operator sees their own value; the pump overspeeds.

![MITM on HMI](img/ot3-mitm-hmi.jpg)

Stop with Ctrl+C (restores ARP). `./lab scenario default` puts the attacker back
on IT. Use `--mode monitor` to only watch the writes go by.
