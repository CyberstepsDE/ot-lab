#!/usr/bin/env python3
"""
OT Lab — Remote Telemetry Unit (RTU-001)
OPC-UA Server, intentionally configured with NO security.

Endpoint : opc.tcp://0.0.0.0:4840/ot-lab/rtu/
Namespace: http://ot-lab.local/rtu  (idx=2)
Object   : RTU-001

Nodes (all anonymously writable — the vulnerability):
  Temperature_TT101   Float  °C
  Pressure_PT201      Float  bar
  FlowRate_FT301      Float  L/min
  Level_LT401         Float  %  (mirrors tank level from OpenPLC)
  Vibration_VT501     Float  mm/s
  Status_ST601        Int32  0=OK 1=WARN 2=ALARM
"""

import asyncio
import math
import logging
from asyncua import Server, ua

logging.basicConfig(level=logging.WARNING)

# Process state updated by the simulator via direct node writes
state = {
    "temperature": 22.5,
    "pressure":    1.013,
    "flow_rate":   45.0,
    "level":       65.0,
    "vibration":   0.8,
}


async def main():
    server = Server()
    await server.init()

    server.set_endpoint("opc.tcp://0.0.0.0:4840/ot-lab/rtu/")
    server.set_server_name("OT-Lab RTU-001 Remote Telemetry Unit")

    # ── No security — anonymous read/write (intentional vulnerability) ──
    server.set_security_policy([ua.SecurityPolicyType.NoSecurity])
    # asyncua API spelling varies slightly across versions
    try:
        server.set_security_IDs(["Anonymous"])
    except AttributeError:
        try:
            server.set_security_ids(["Anonymous"])
        except AttributeError:
            pass  # Older asyncua defaults to anonymous — that's fine for this lab

    idx = await server.register_namespace("http://ot-lab.local/rtu")
    objects = server.nodes.objects

    rtu = await objects.add_object(idx, "RTU-001")

    nodes = {
        "Temperature_TT101": await rtu.add_variable(idx, "Temperature_TT101", 22.5),
        "Pressure_PT201":    await rtu.add_variable(idx, "Pressure_PT201",    1.013),
        "FlowRate_FT301":    await rtu.add_variable(idx, "FlowRate_FT301",    45.0),
        "Level_LT401":       await rtu.add_variable(idx, "Level_LT401",       65.0),
        "Vibration_VT501":   await rtu.add_variable(idx, "Vibration_VT501",   0.8),
        "Status_ST601":      await rtu.add_variable(idx, "Status_ST601",      ua.Int32(0)),
    }

    # Make all nodes writable (no auth needed)
    for node in nodes.values():
        await node.set_writable()

    print("[RTU] ============================================")
    print("[RTU] OPC-UA Server started")
    print("[RTU] Endpoint: opc.tcp://0.0.0.0:4840/ot-lab/rtu/")
    print("[RTU] Security: NONE (anonymous read/write)")
    print("[RTU] Namespace idx=2: http://ot-lab.local/rtu")
    print("[RTU] Object: RTU-001 with 6 nodes")
    print("[RTU] ============================================")

    async with server:
        t = 0
        while True:
            # Add natural variation to readings
            noise     = math.sin(t * 0.07) * 0.4
            temp      = state["temperature"] + noise * 0.8
            pressure  = state["pressure"]    + noise * 0.005
            flow      = state["flow_rate"]   + noise * 2.5
            level     = state["level"]
            vibration = state["vibration"]   + abs(noise) * 0.1

            # Status
            status = 0
            if temp > 35 or pressure > 1.5 or level > 90 or level < 10:
                status = 1
            if temp > 45 or pressure > 2.0 or level > 95 or level < 5:
                status = 2

            await nodes["Temperature_TT101"].write_value(round(temp, 2))
            await nodes["Pressure_PT201"].write_value(round(pressure, 4))
            await nodes["FlowRate_FT301"].write_value(round(flow, 1))
            await nodes["Level_LT401"].write_value(round(level, 1))
            await nodes["Vibration_VT501"].write_value(round(vibration, 3))
            await nodes["Status_ST601"].write_value(ua.Int32(status))

            t += 1
            await asyncio.sleep(1)


if __name__ == "__main__":
    asyncio.run(main())
