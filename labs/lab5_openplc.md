# Lab 5 — OpenPLC Logic Manipulation (Stuxnet-Style Attack)

**Difficulty:** ⭐⭐⭐  
**Time:** 35 minutes  
**Tools:** `08_openplc_takeover.py`, browser, Modbus client

---

## Objectives

1. Exploit default credentials on the OpenPLC web IDE
2. Understand IEC 61131-3 ladder logic and Structured Text
3. Upload and deploy a modified PLC program that disables safety alarms
4. Observe the impact in FUXA SCADA and via Modbus
5. Understand what makes this the most impactful class of ICS attack

---

## Background

Every previous lab attack sent Modbus or protocol commands to *influence* the PLC from the outside. This lab attacks the PLC itself — replacing the control logic.

**Why this is different:**
- Modbus injection (Lab 2): The PLC logic runs correctly, but we feed it wrong data or override outputs
- **Logic manipulation (this lab)**: The PLC logic itself is wrong — it behaves incorrectly on every scan cycle, indefinitely, even after the attacker disconnects

**Real-world precedent:**

| Attack | Target | Technique |
|--------|--------|-----------|
| **Stuxnet** (2010) | Siemens S7-315/417, Iran nuclear facility | Modified S7 program to overdrive centrifuges while reporting normal |
| **INDUSTROYER** (2016) | Ukrainian power grid | Issued IEC-104 switching commands directly |
| **TRITON/TRISIS** (2017) | Schneider Triconex safety system | Modified safety logic to fail silently |
| **Oldsmar** (2021) | Florida water treatment | Operator saw cursor move, NaOH raised to toxic level |

All of these attacks involved an attacker who had reached the engineering/management layer of an ICS and modified what the PLC *thinks* it should do.

---

## Tasks

### Task 5.1 — Explore the OpenPLC Web IDE

Open in a browser: **http://localhost:8080**

Log in with: `openplc` / `openplc`

Explore:
1. **Dashboard** — Is the PLC running? What program is loaded?
2. **Programs** — Find `pump_station.st`. What does the ladder logic look like?
3. **Monitoring** — Watch the live register values while the process runs
4. **Hardware** — What hardware configuration is set?

**Questions:**
- These are the default credentials from the OpenPLC project. How common is this in real deployments?
- The web IDE has no HTTPS. What risk does this create on an OT network?
- Could you modify the program directly in the web IDE (without running the attack script)?

---

### Task 5.2 — Read the Legitimate PLC Program

Look at the pump_station.st source code in the IDE or read it:
```bash
# From attacker container
cat /attacks/scripts/08_openplc_takeover.py | grep -A 30 "RESTORE_ST"
```

Map the logic to English:
- When does pump_1 start?
- When does pump_2 start?
- When does alarm_high fire?
- What does emergency_stop do?

---

### Task 5.3 — Run the Takeover Attack

```bash
python3 scripts/08_openplc_takeover.py
```

This will:
1. Authenticate with default credentials
2. Upload `malicious.st` — a modified version with alarms disabled and setpoints raised to 99%
3. Compile and deploy

Watch the compilation progress in the terminal.

---

### Task 5.4 — Verify the Attack Succeeded

**Method A — Check FUXA SCADA (http://localhost:1881):**
- Does the high-level alarm appear even when tank > 80%?

**Method B — Check Modbus registers:**
```bash
python3 scripts/01_modbus_recon.py --live
```
Watch HR4 (alarm_high) as level rises above 800. Does it stay at 0?

**Method C — Check OpenPLC IDE:**
- Go to http://localhost:8080 → Programs
- Is `malicious.st` now the active program?

**Questions:**
- The tank is now filling to 99% without any alarm. What physical consequence would this have at a real water treatment plant?
- An operator looking at FUXA would see normal operations — is there anything visible that would alert them?
- How long could this attack go undetected?

---

### Task 5.5 — Restore and Compare

```bash
python3 scripts/08_openplc_takeover.py --restore
```

Verify alarms work again with `--live` monitor.

**Difference between the malicious and legitimate programs:**

| Feature | Legitimate | Malicious |
|---------|-----------|----------|
| sp_high | 800 (80%) | 990 (99%) |
| sp_low | 200 (20%) | 10 (1%) |
| alarm_high | `level > 900` | Always 0 |
| alarm_low | `level < 100` | Always 0 |

---

### Task 5.6 — Bonus: Write Your Own Malicious Program

Modify the malicious program to:
1. Force pump_1 ON regardless of level (comment: `pump_1_cmd := 1; (* always on *)`)
2. Use the OpenPLC web IDE to upload and start it
3. Observe the tank filling uncontrollably

---

## Discussion

1. **Detection:** What log entry in OpenPLC would reveal this attack? Where should that log be sent?
2. **Hashing:** If you hash the compiled PLC program binary at deployment and compare daily, would that detect this attack?
3. **Change management:** Real plants require change control for PLC modifications. How does this attack bypass that?
4. **Air gap:** This OpenPLC is reachable from the attacker container. How did the attacker get into the OT network in the first place?

---

## Further Reading

- [ICS-CERT Stuxnet Advisory](https://www.cisa.gov/uscert/ics/advisories/ICSA-10-272-01)
- [TRITON Analysis — Dragos](https://www.dragos.com/resource/trisis-analyzing-safety-system-targeting-malware/)
- [MITRE ATT&CK for ICS: T0873 (Project File Infection)](https://attack.mitre.org/techniques/T0873/)

---

See [solutions/lab5_solutions.md](solutions/lab5_solutions.md) for expected outputs and answers.
