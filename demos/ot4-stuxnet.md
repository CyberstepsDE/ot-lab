# OT 4 — Stuxnet-style: HMI shows normal, the pump runs hot

**Goal:** a tampered PLC program that forges the values it reports.

```bash
./lab scenario stuxnet
```

The program forces pump 1 to run at 95 % internally but writes a calm 50 % and
safe pressure to the input registers the HMI reads. The control room sees a
normal pump; the only "tell" is the motor temperature: 90 °C instead of the
usual 55 °C (it climbs to the 90 °C cap within seconds of the program loading).

Look at the Pump Station screen in FUXA (http://localhost:1881): speed 50,
discharge 3208 mbar, all green, but pump 1 reads 90 C.

![HMI shows 50 %, motor at 90 C](img/ot4-stuxnet-hmi.jpg)

`./lab attack 01_recon.py` also reads speed 50 (set 50), but it does not print
pump 1's motor temperature (IR 11). The historian shows the jump:
http://localhost:8086/api/series?tag=pump1_motor_temp&mins=10 (55 → 90 while
`pump1_speed` stays 50). Full output: [ot4-stuxnet-output.txt](ot4-stuxnet-output.txt).

What is really running: OpenPLC (http://localhost:8080, openplc/openplc) →
Dashboard names the file `aquavia_pump_stuxnet.st`.

![OpenPLC dashboard: tampered program loaded](img/ot4-stuxnet-truth.jpg)

Restore: `./lab scenario default`. Links to OT 6 (how plants detect a changed
program: backups, hashes, comparing running vs approved logic).
