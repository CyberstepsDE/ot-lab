# OT 2 — Read the whole plant with no login (recon)

**Goal:** show that Modbus has no authentication — anyone on the network reads
(and could write) the same registers the HMI uses.

```bash
./lab attack 01_recon.py        # reads coils, inputs, holding regs from PLC 1
```

Expected output (values match the FUXA control room and the pcap):

```
  Modbus Recon - Pump Station  10.10.1.10:502
[+] Connected - NO authentication required
  Pump 1       RUNNING     Speed:   50% (set:50)  V1=O V2=O V3=C
  Pump 2       STOPPED     Speed:    0% (set:50)  V1=C V2=C V3=O
  IR[1] pressure_in 2758 mbar | IR[2] pressure_out 3208 mbar | IR[3] flow_rate_in 35 L/s
  ATTACK SURFACE  (writable with no credentials)
  Coil[0]  pump1_start     True   Write False -> stop pump 1
  HR[10]   pump1_speed_in  50     Write 9999 -> overspeed pump 1
```

![recon output](img/ot2-recon.png)

Talking point: the same registers the HMI reads, anyone on the field network can
read and write. `IR10` is the pump-1 speed the HMI shows; `HR10` is the writable
setpoint the overspeed attack targets.
