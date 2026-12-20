# OT 2 — Asset inventory: find devices and versions

**Goal:** build the asset inventory, the first step of OT security ("you cannot
protect what you don't know").

```bash
./lab attack 07_inventory.py     # sweeps the field net, fingerprints each device
```

Expected output:

```
Aquavia asset inventory - sweeping 10.10.1.0/24
10.10.1.10     [Modbus,S7comm,OpenPLC-web]   OpenPLC pump PLC
10.10.1.11     [Modbus]   VendorName=Aquavia  ProductCode=AQ-RTU-200  Revision=1.4.2
10.10.1.20     [S7comm]   S7-Module=6ES7 212-1AE40-0XB0  S7-FW=V 4.2.3
10.10.1.21     [Modbus]   VendorName=Janitza  ProductCode=UMG 604  Revision=2.1
10.10.1.22     [OPC UA]   OPC UA anonymous (NoSecurity)
10.10.1.23     [HTTP]     AXIS P1375 Network Camera  Firmware=10.12.114
10.10.1.24     [HTTP]     APC Smart-UPS 1500  Firmware=UPS 09.8 / AOS 06.8.0
7 device(s) found.
```

![inventory output](img/ot2-inventory.png)

The sweep skips `10.10.1.1` (the Docker bridge gateway, not a plant device);
`--all` includes it. Next exercise: map each vendor + firmware to CISA ICS / CVE
advisories, then decide patch / wait / compensate.

## Students run real `nmap` too

The emulated devices answer the standard NSE scripts, so students get the same
result with real tools from the attacker container:

```bash
docker exec -it aquavia-attacker nmap -n -Pn -p 502 --script modbus-discover 10.10.1.21
docker exec -it aquavia-attacker nmap -n -Pn -p 102 --script s7-info          10.10.1.20
```

`modbus-discover` returns the Janitza vendor/product/firmware via Modbus device
identification; `s7-info` reports the S7-1200 module `6ES7 212-1AE40-0XB0` and
**Version 4.2.3**.

![nmap modbus-discover](img/ot2-nmap-modbus.png)
![nmap s7-info](img/ot2-nmap-s7info.png)
