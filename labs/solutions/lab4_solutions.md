# Lab 4 Solutions — OPC-UA Anonymous Access

## Task 4.1 — Security Policy Output

```
Server security configuration:
  Policy: None                  Mode: None
```

This means: No TLS, no signing, no encryption — all traffic is plaintext.

## Task 4.2 — Custom Browser Output

```
Connected as: urn:freeopcua:python:server

Live sensor readings:
  Temperature_TT101            = 22.87
  Pressure_PT201               = 1.014
  FlowRate_FT301               = 47.3
  Level_LT401                  = 49.5
  Vibration_VT501              = 0.823
  Status_ST601                 = 0
```

## Task 4.3 — Write Attack Output

```
[+] Connected anonymously — no credentials

  Original values:
    Temperature: 22.87 °C
    Pressure:    1.0141 bar
    Flow:        47.3 L/min

  [*] Injecting false sensor data...
      Temperature → 55.0 °C   (critical over-temperature)
      Pressure    → 3.1 bar   (over-pressure)
      Flow        → 0.0 L/min (no flow — pump failure)
      Status      → 2 (ALARM)

  Verified in OPC-UA server:
    Temperature: 55.0 °C
    Pressure:    3.1 bar
    Flow:        0.0 L/min
    Status:      ALARM

  ✓ Anonymous write succeeded — no credentials needed!
```

**FUXA SCADA behaviour:**
Any tags connected to the RTU will show the injected values.
A configured alarm widget would show ALARM state.
Operators might initiate an emergency shutdown based on false readings.

**Why false alarms are dangerous beyond SCADA display:**
- Operators may shut down the plant unnecessarily (production loss)
- If alarms are frequent, operators may start ignoring them ("alarm fatigue")
- During a real incident, false alarms mask the real problem
- In safety-critical plants (nuclear, chemical), wrong response to false alarms can itself be dangerous

## Task 4.4 — Subscription Output

```
Subscribed — receiving live updates (Ctrl+C to stop):
  Change: ns=2;i=1003 = 49.2
  Change: ns=2;i=1003 = 49.4
  Change: ns=2;i=1004 = 47.1
  ...
```

**Detection difficulty:**
- Polling: generates periodic TCP connections — detectable with connection count monitoring
- Subscription: ONE connection, server pushes updates — harder to detect
- Both produce outbound traffic from the OT network — anomaly detection on unusual destinations would catch this

## Discussion Answers

1. **Why OPC-UA security not enabled:**
   - Requires PKI infrastructure (CA, cert lifecycle management)
   - Legacy SCADA systems don't support OPC-UA security
   - "It works without security" — operators favour availability
   - Complex to configure in TIA Portal / SCADA vendors

2. **SecurityMode = None vs Sign:**
   - None: No security, plaintext, no auth
   - Sign: Messages are digitally signed (integrity) but NOT encrypted (confidentiality)
   - SignAndEncrypt: Messages signed and encrypted (both integrity + confidentiality)
   - Certificate auth required for Sign and SignAndEncrypt

3. **Anonymous write vs Modbus write:**
   - Both write false values — equivalent impact
   - OPC-UA writes are more expressive (can write typed data, timestamps)
   - OPC-UA has an audit log (if enabled) — Modbus doesn't
   - OPC-UA subscriptions allow covert monitoring (more dangerous)

4. **IDS signature for subscription attack:**
   ```
   # OPC-UA CreateSubscription service (service ID 0x13C / 316)
   alert tcp any any -> 192.168.10.30 4840 (
     msg:"OPC-UA CreateSubscription from unexpected client";
     content:"|3c 01|"; offset:20;  # ServiceId = 0x013C
     not ip.src == 192.168.10.40;   # Not from known SCADA
     sid:1000002;
   )
   ```
