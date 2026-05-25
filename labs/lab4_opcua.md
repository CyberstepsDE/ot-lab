# Lab 4 — OPC-UA Anonymous Access

**Difficulty:** ⭐⭐  
**Time:** 25 minutes  
**Tools:** `04_opcua_recon.py`, `05_opcua_attack.py`, `asyncua`

---

## Objectives

1. Understand the OPC-UA information model and node hierarchy
2. Connect anonymously and browse the entire node tree
3. Read and write sensor values without credentials
4. Understand why even "modern" protocols are often misconfigured

---

## Background

**OPC-UA** (OPC Unified Architecture) is the modern standard for industrial interoperability, designed to replace the older OPC Classic (DCOM-based). It supports:
- Hierarchical information models (objects, variables, methods)
- Multiple security modes: None, Sign, SignAndEncrypt
- Certificate-based authentication

**The catch:** Security is optional. Many deployments use `SecurityMode = None` with anonymous access enabled — exactly our RTU. This is a real-world misconfiguration seen in field deployments because:
- Certificates are complex to manage
- Legacy systems don't support OPC-UA security
- Operators prioritise uptime over security

Our OPC-UA RTU exposes six sensor nodes, all anonymously readable AND writable.

---

## Tasks

### Task 4.1 — Anonymous Browse

```bash
python3 scripts/04_opcua_recon.py
```

**Questions:**
- What security policy did the server advertise?
- What objects and variables are in the namespace?
- Could an attacker deduce the physical process from the node names alone?

---

### Task 4.2 — Write a Custom OPC-UA Browser

```python
python3 << 'EOF'
import asyncio
from asyncua import Client

async def browse():
    async with Client("opc.tcp://192.168.10.30:4840/ot-lab/rtu/") as client:
        print("Connected as:", client.application_uri)

        root = client.nodes.root
        objects = await root.get_child(["0:Objects"])
        rtu = await objects.get_child(["2:RTU-001"])

        sensors = [
            "Temperature_TT101",
            "Pressure_PT201",
            "FlowRate_FT301",
            "Level_LT401",
            "Vibration_VT501",
            "Status_ST601",
        ]
        print("\nLive sensor readings:")
        for name in sensors:
            node = await rtu.get_child([f"2:{name}"])
            val  = await node.read_value()
            print(f"  {name:<28} = {val}")

asyncio.run(browse())
EOF
```

---

### Task 4.3 — Write False Sensor Values (No Auth)

```bash
python3 scripts/05_opcua_attack.py
```

Watch FUXA SCADA (http://localhost:1881) while the attack runs.

**Questions:**
- Did the write succeed without any credentials?
- Did FUXA display the false alarm values?
- An operator seeing critical alarms might take drastic action (shut down plant). Why is false alarm injection dangerous beyond just the SCADA display?

---

### Task 4.4 — Subscription Attack (Covert Monitoring)

An attacker can subscribe to value changes — meaning they receive updates automatically without polling:

```python
python3 << 'EOF'
import asyncio
from asyncua import Client
from asyncua.common.subscription import SubHandler

class MyHandler(SubHandler):
    def datachange_notification(self, node, val, data):
        print(f"  Change: {node} = {val}")

async def monitor():
    async with Client("opc.tcp://192.168.10.30:4840/ot-lab/rtu/") as client:
        objects = await client.nodes.root.get_child(["0:Objects"])
        rtu = await objects.get_child(["2:RTU-001"])
        level_node = await rtu.get_child(["2:Level_LT401"])
        pump_node  = await rtu.get_child(["2:FlowRate_FT301"])

        handler = MyHandler()
        sub = await client.create_subscription(500, handler)
        await sub.subscribe_data_change([level_node, pump_node])

        print("Subscribed — receiving live updates (Ctrl+C to stop):")
        try:
            await asyncio.sleep(30)
        except KeyboardInterrupt:
            pass
        await sub.delete()

asyncio.run(monitor())
EOF
```

**Questions:**
- How does a subscription differ from polling in terms of network detectability?
- An attacker monitoring a plant's process data for weeks before an attack — what would they learn?

---

### Task 4.5 — Compare Security Posture Across All Three Devices

| Check | OpenPLC (Modbus) | Conpot (S7) | RTU (OPC-UA) |
|-------|-----------------|-------------|--------------|
| Authentication | ❌ | ❌ | ❌ |
| Encryption | ❌ | ❌ | ❌ |
| Read access | Anyone | Anyone | Anyone |
| Write access | Anyone | Partial | Anyone |
| Protocol standard | IETF published | Proprietary | IEC 62541 |

---

## Discussion

1. OPC-UA has excellent security features. Why are they so often not enabled?
2. What is the difference between `SecurityMode = None` and `SecurityMode = Sign`?
3. How does anonymous write access to a sensor node differ in impact from Modbus write?
4. Could an IDS detect the subscription attack in Task 4.4? What would the signature look like?

---

See [solutions/lab4_solutions.md](solutions/lab4_solutions.md) for expected outputs.
