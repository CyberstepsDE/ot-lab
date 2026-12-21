# OT 1 — Start the plant, open the control room

**Goal:** bring Aquavia up and see the live pump station in FUXA.

```bash
git clone https://github.com/CyberstepsDE/ot-lab.git && cd ot-lab   # once, in the Kali VM
./lab start       # first run pulls the prebuilt images (~0.8 GB download, a few minutes)
./lab status      # wait until plc1, plc2, hmi, historian all show OK
```

Open **http://localhost:1881** (FUXA). The control room shows pump 1 running at
50 %, discharge ~3208 mbar, flow ~35 L/s, motor 55 °C — all read live from the
PLC over Modbus. Open **http://localhost:8080** (`openplc`/`openplc`) to see the
program in the OpenPLC web IDE; note it is already in **RUN** mode.

![pump station](img/ot1-pump-station.png)

Talking points: the HMI is just a Modbus client; the PLC runs the logic; the
runtime started on boot (no "Start PLC" needed).

The control room has two screens (menu, bottom-left): the **Pump Station** and a
**Reservoir & Chlorine** screen with live level, chlorine, turbidity and flows
from PLC 2.

![reservoir screen](img/ot1-reservoir.png)
