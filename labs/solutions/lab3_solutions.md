# Lab 3 Solutions — S7 Reconnaissance

## Task 3.1 — nmap s7-info Expected Output

```
PORT    STATE SERVICE  VERSION
102/tcp open  iso-tsap Siemens S7 PLC
| s7-info:
|   Module: 6ES7 214-1BD23-0XB8
|   Basic Hardware: 6ES7 214-1BD23-0XB8
|   Version: 2.00.12
|   System Name: SIMATIC 300(1)
|   Module Type: CPU 315-2 PN/DP
|   Serial Number: S C-X4U421302009
|   Plant Identification:
|_  Copyright: Original Siemens Equipment
```

**What this tells an attacker:**
- Exact CPU model → look up known CVEs for this model
- Firmware version → older firmware = more vulnerabilities
- Serial number → can be used to clone the PLC identity
- System name → confirms this is a Siemens SIMATIC environment

## Task 3.2 — python-snap7 Output

```
Connected

CPU Information:
  Module type       CPU 315-2 PN/DP
  Serial #          S C-X4U421302009
  Plant ID
  AS name           SIMATIC 300(1)
  Module name       CPU 315-2 PN/DP
  Copyright         Original Siemens Equipment

CPU State: RUN

DB1 raw: 4a 01 01 46 46 00 00 00

  Offset   Name                 Raw    Decoded
  --------------------------------------------------
  DBB0     chemical_level       74     74%
  DBB1     dosing_pump          1      ON
  DBB2     mixing_motor         1      ON
  DBB3     ph_value             70     pH 7.0
  DBB4     target_ph            70     pH 7.0
  DBB5     emergency_stop       0      OFF
  DBB6     alarm_low_chem       0      OK
  DBB7     alarm_ph_out         0      OK
```

## Task 3.3 — Write to S7

Conpot typically denies writes (it's a honeypot):
```
Write failed: b'error'
(Conpot may restrict writes — this is common in older Siemens PLCs too)
```

On a **real unprotected S7-300**:
```python
client.write_area(Areas.DB, 1, 5, bytes([1]))
# Succeeds — emergency stop is now set
```
The CPU would force all outputs to 0 (safe state) and the process would stop.

`client.plc_stop()` on a real device would transition the CPU to STOP mode,
halting all ladder logic execution immediately.

## Discussion Answers

1. **Why no auth on S7-300/400:** Designed in the 1990s for closed factory networks.
   Physical security was the assumed protection model. Connecting industrial
   networks to corporate/internet networks was not anticipated.

2. **Stuxnet and S7 protocol:**
   Stuxnet used the S7comm protocol via a STEP 7 DLL intercept. It:
   - Intercepted S7 read/write calls at the Windows API level
   - Replicated itself to PLCs via Siemens PG (programming device) connections
   - Modified the S7-315/417 programs to overdrive centrifuge motors
   - Reported normal readings back to operators (rootkit behaviour)

3. **S7-1500 improvements:**
   - Access levels 1-4 with passwords
   - TLS-encrypted S7comm+ protocol
   - Copy protection for programs
   - Integrity protection of firmware
   Still optional, still frequently misconfigured in production.

4. **Detecting unauthorized S7 connections:**
   - Log all ISO-TSAP/S7comm connections on the PLC
   - Alert on connections from unexpected source IPs
   - Siemens TIA Portal can log access events
   - Network IDS signature for S7 connection setup (COTP CR packets)
