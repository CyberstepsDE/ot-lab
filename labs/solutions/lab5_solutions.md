# Lab 5 Solutions — OpenPLC Takeover

## Task 5.1 — Web IDE Exploration

URL: http://localhost:8080
Login: openplc / openplc

The dashboard shows:
- PLC Status: Running
- Program name: pump_station
- Last compile time
- Hardware configuration: blank (softlogic mode)

**Default credentials risk:**
The OpenPLC project ships with `openplc/openplc` as defaults.
Industry surveys show 30-50% of deployed industrial web interfaces
use default or weak credentials (Shodan research, 2022).

**No HTTPS risk:**
Credentials transmitted in plaintext. On an OT network with a MitM
attacker (see Lab 7), credentials can be captured. An attacker who
captures the session cookie can impersonate an engineer indefinitely.

## Task 5.2 — Legitimate Program Logic

```
When does pump_1 start?   When tank_level < setpoint_low (200 = 20%)
When does pump_2 start?   When tank_level < 100 (10%) — backup only
When does alarm_high fire? When tank_level > 900 (90%)
What does estop do?       Sets pump_1_cmd=0 and pump_2_cmd=0, overrides all
```

## Task 5.3 — Takeover Script Output

```
  [1/4] Authenticating at http://192.168.10.10:8080 ...
        ✓ Login succeeded (default credentials worked)
  [2/4] Uploading malicious.st...
        Upload HTTP 200
  [3/4] Compiling...
        Compile HTTP 200  (waiting 10s for build...)
  [4/4] Starting PLC...
        Start HTTP 200
```

## Task 5.4 — Verification

**Method B — Modbus live monitor with malicious program:**
```
HR0   tank_level    573     57.3%
HR2   pump_1_cmd    1       ON
HR4   alarm_high    0       OK   ← WRONG: should be 1 when level > 90%
HR6   setpoint_high 990     (raised from 800)
```

Tank level will rise to 95-99% with alarm_high stuck at 0.
The FUXA HMI shows no alarms even at 98%.

**Physical consequence at a real water treatment plant:**
- Tank overflow: flooding of plant floor, loss of treated water
- Safety shutdown: if overflow sensors trigger (separate system), emergency stop
- If no overflow sensor: pump runs until physically constrained
- Downstream: no water supplied if both tanks overflow at once

**Detection visibility:**
- Without OpenPLC change log: nothing visible in HMI
- With change log (access events): "Program upload by openplc from 192.168.10.100 at 14:23:17"
- With file integrity monitoring: hash of compiled program changed

**How long undetected:**
- Without automated detection: could be weeks
- Until operators notice tank behaviour differs from expected
- Or until a physical alarm triggers (overflow detector, pressure switch)

## Task 5.5 — Comparison Table After Restore

After `--restore`, verify:
```
HR4 alarm_high = 1   when level > 90%   (working again)
HR6 setpoint_high = 800                 (restored)
```

## Discussion Answers

1. **Detection via logs:**
   OpenPLC logs program uploads in its SQLite database.
   Log entries should be forwarded to a SIEM (Wazuh, Splunk).
   Alert: "PLC program modified outside maintenance window"

2. **Binary hash:**
   Yes, if you hash the compiled `/workdir/openplc.bin` at known-good state
   and compare daily, any program change would be detected.
   This is analogous to file integrity monitoring (FIM) in IT security.
   Tripwire/AIDE can be used in OT contexts.

3. **Change management bypass:**
   Real plants require a Management of Change (MOC) process:
   - Request form, approver signature, test in offline environment
   - This attack bypasses MOC entirely — no request was filed
   - Defence: require two-person authentication for PLC uploads
   - Siemens TIA Portal access control supports this

4. **Initial access:**
   The attacker was already on the OT network (192.168.10.100).
   Typical initial access paths in real incidents:
   - Phishing → IT → pivot through misconfigured firewall to OT
   - Compromised vendor VPN (SolarWinds-style supply chain)
   - USB drop at plant (Stuxnet's initial vector)
   - Exposed RDP/VPN on OT jump server
