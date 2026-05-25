# Lab 6 — Denial of Service

**Difficulty:** ⭐⭐  
**Time:** 20 minutes  
**Tools:** `06_dos.py`

---

## Objectives

1. Flood an unprotected PLC with Modbus requests
2. Observe the impact on PLC responsiveness and the SCADA display
3. Understand why DoS is particularly dangerous in ICS (unlike IT systems)
4. Implement a basic rate-limiting mitigation

---

## Background

In IT security, a DoS attack is disruptive. In OT security, a DoS attack can be **physically catastrophic**:
- A PLC that stops responding to its sensors may hold the last known state (e.g., pump stays ON indefinitely)
- A SCADA system that loses connection to a PLC shows "comm error" — operators fly blind
- Cascading failures are possible if multiple PLCs become unreachable

**Why PLCs are vulnerable:**
- Designed for reliability on closed networks — no rate limiting
- Small embedded processors (often single-core, hundreds of MHz)
- Modbus TCP has no handshake overhead — an attacker can send thousands of requests per second per thread

The **Modbus TCP flood** we use is a simple FC3 read request (12 bytes). Each request is valid Modbus — the PLC must process it.

---

## Tasks

### Task 6.1 — Baseline Measurement

Before attacking, measure normal PLC response time:

```python
python3 << 'EOF'
import time
from pymodbus.client import ModbusTcpClient

c = ModbusTcpClient('192.168.10.10', port=502)
c.connect()

times = []
for _ in range(20):
    t0 = time.time()
    r  = c.read_holding_registers(0, 10, slave=1)
    times.append((time.time() - t0) * 1000)

c.close()
print(f"Response times (ms): min={min(times):.1f}  avg={sum(times)/len(times):.1f}  max={max(times):.1f}")
EOF
```

Record your baseline. You'll compare during/after the attack.

---

### Task 6.2 — Run the DoS Attack

In one terminal:
```bash
python3 scripts/06_dos.py --threads 20 --duration 30
```

In a second terminal (while the attack is running):
```python
# Keep measuring response times during attack
python3 << 'EOF'
import time
from pymodbus.client import ModbusTcpClient

for _ in range(10):
    c = ModbusTcpClient('192.168.10.10', port=502)
    c.timeout = 2
    t0 = time.time()
    if c.connect():
        r = c.read_holding_registers(0, 10, slave=1)
        t = (time.time()-t0)*1000
        print(f"Response: {'OK' if not r.isError() else 'ERROR'}  {t:.0f}ms")
    else:
        print(f"Connection failed after {(time.time()-t0)*1000:.0f}ms")
    c.close()
    time.sleep(3)
EOF
```

**Questions:**
- How did response time change during the flood?
- Did FUXA SCADA show a connection error?
- What was the approximate maximum request rate (shown in the attack script)?

---

### Task 6.3 — Escalate: More Threads

Try with more threads — what happens?
```bash
python3 scripts/06_dos.py --threads 50 --duration 20
```

---

### Task 6.4 — Impact Assessment

After the DoS, check if the PLC recovered:
```bash
python3 scripts/01_modbus_recon.py
```

Check whether the process state is consistent:
- Is the tank at the level you'd expect given the pump state during the DoS?
- Did the PLC hold its last output state, or reset?

---

### Task 6.5 — Bonus: iptables Rate Limiting

From the attacker container, simulate what a firewall rule would do:
```bash
# This would be on the PLC/firewall to rate limit Modbus connections
# (demonstration command — requires iptables and root)
iptables -A INPUT -p tcp --dport 502 -m connlimit --connlimit-above 5 -j DROP
iptables -A INPUT -p tcp --dport 502 -m limit --limit 100/s -j ACCEPT
iptables -A INPUT -p tcp --dport 502 -j DROP

# Remove the rules
iptables -F INPUT
```

---

## Discussion

1. A PLC that stops responding during a DoS — what happens to the physical process?
   - Pump stays in last state (ON or OFF)
   - In a real plant, operators would likely switch to manual control. How quickly can they do that?

2. Compare DoS impact: IT web server vs. PLC
   - Web server: degraded user experience, requests queue
   - PLC: control loop disrupted, physical process continues without control

3. What rate limit would you apply to port 502? What's the legitimate polling frequency of the HMI?

4. **IEEE 802.1Q VLANs** are often recommended for OT network segmentation. How would proper VLAN segmentation limit this attack?

---

See [solutions/lab6_solutions.md](solutions/lab6_solutions.md) for expected outputs.
