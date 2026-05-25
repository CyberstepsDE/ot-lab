# Lab 2 Solutions — Modbus Exploitation

## Task 2.1 — Register Read Expected Output

```
  Addr   Name                   Type             Raw     Value
  -----------------------------------------------------------------
  HR0    tank_level             Process Input    487     48.7%  (487/1000)
  HR1    inlet_flow             Process Input    45      45 L/min
  HR2    pump_1_cmd             PLC Output       1       ON
  HR3    pump_2_cmd             PLC Output       0       OFF
  HR4    alarm_high             PLC Output       0       OK
  HR5    alarm_low              PLC Output       0       OK
  HR6    setpoint_high          Config           800     800  (80%)
  HR7    setpoint_low           Config           200     200  (20%)
  HR8    emergency_stop         Safety           0       OFF
  HR9    scan_counter           Diagnostic       1247
```

**Interpretation:** Tank at 48.7%, pump running (because level < 80%), no alarms.
Scan counter shows PLC is running and incrementing each 100ms scan.

## Task 2.2 — Writing E-Stop

Expected output after write:
```
Written. Reading back:
HR8 = 1
```

After restoring (write 0):
```
HR8 = 0
```

## Task 2.3 — Attack 1: Emergency Stop

Expected output:
```
[ATTACK 1] Emergency Stop Injection
  Writing HR8 = 1

  Before: Pump1=ON   Level=48.7%  EStop=0
  After:  Pump1=OFF  Level=47.9%  EStop=1

  ✓ Attack successful — pump stopped
  Tank drains at 1.5 units/s — empties in ~320s
```

**FUXA SCADA behaviour:** Pump indicator changes from green to red/off.
Tank level trend starts declining. No alarm fires yet (alarm_low triggers at 10%).

**How operator would notice:** Unusual decline in tank level trend.
If operators check the PLC status registers — HR8=1 is visible.

## Task 2.4 — Attack 2: Sensor Spoofing

During attack, live output shows:
```
  Level(fake)=95%  Pump1=OFF  HighAlarm=OK
```

Even though real level is dropping, PLC sees 95% → pump stays OFF.
HighAlarm stays OK because the fake value (950) is below 900 threshold.

**Real-world parallel:** The 2021 Oldsmar, Florida water treatment attack raised
sodium hydroxide concentration 111x. The operator noticed because the cursor moved
on the SCADA screen — the attack was caught by observation, not detection systems.

**IDS signature for this attack:**
- Detect FC16 writes to HR0 (address 0) coming from a source that is not the
  known simulator IP (192.168.10.50)
- OR detect HR0 value changing faster than physically possible (tank physics limits)

## Task 2.5 — Attack 3: Setpoints

```
  Before: sp_high=800  sp_low=200
  After:  sp_high=990  sp_low=10
  ✓ Setpoints modified
```

Operational meaning:
- Tank now fills to 99% before pump stops (vs 80% before)
- Alarm_high fires at 90% — still fires, but tank runs far higher before pump stops
- Physical overflow risk if alarm isn't acted on within minutes

"Slow burn": nothing looks wrong immediately. System runs a bit higher.
An operator might think "setpoints were adjusted by maintenance" and not investigate.

## Task 2.6 — Raw Socket Packet

```
Raw packet: 00010000000601030000000a
Response:   000100000017010314....
```

Response structure:
- Bytes 0-5: MBAP header (transaction ID, protocol, length)
- Byte 6: Unit ID (0x01)
- Byte 7: Function code (0x03 = Read Holding Registers)
- Byte 8: Byte count (0x14 = 20 bytes = 10 registers × 2 bytes)
- Bytes 9-28: Register values (big-endian uint16)

## Discussion Answers

1. Modbus was not designed for security — it was designed for reliability on closed RS-485 serial buses where physical access was the security model.

2. Authentication for Modbus: Modbus Security (RFC 8628) wraps Modbus TCP inside TLS with certificate authentication. Rarely deployed because: requires TLS termination on PLC (processing overhead), certificate management in OT is complex, breaks legacy SCADA software.

3. Modbus Security not widely deployed: PLC firmware updates are rare (fear of downtime), OT teams lack PKI expertise, legacy HMI/SCADA software doesn't support it.

4. IDS signature for sensor spoofing:
   ```
   alert tcp any any -> 192.168.10.10 502 (
     msg:"Modbus HR0 write from unexpected source";
     flow:established,to_server;
     content:"|00 00 00|"; offset:2; depth:2;  # Modbus protocol ID
     byte_test:1,=,0x10,7;                      # FC16
     byte_test:2,=,0,8;                          # Start address = 0 (HR0)
     not ip.src == 192.168.10.50;               # Not from known simulator
     sid:1000001;
   )
   ```
