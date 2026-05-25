#!/usr/bin/env python3
"""
OT Lab — Process Simulator
Drives the water treatment plant physics.

Connects to:
  OpenPLC via Modbus TCP  — writes sensor data, reads pump commands
  RTU via OPC-UA          — updates remote sensor readings

Physics model (water tank):
  Capacity  : 1000 units  (1000 = 100%)
  Fill rate : +8  units/s  when pump_1 ON
  Fill extra: +4  units/s  when pump_2 ON (backup)
  Drain     : -1.5 units/s constant (outflow)
"""

import asyncio
import math
import os
import sys
import time
import logging

from pymodbus.client import AsyncModbusTcpClient
from asyncua import Client as OpcuaClient

logging.basicConfig(level=logging.WARNING)

PLC_IP      = os.getenv("PLC_IP",      "192.168.10.10")
PLC_PORT    = int(os.getenv("PLC_PORT",    "502"))
RTU_IP      = os.getenv("RTU_IP",      "192.168.10.30")
RTU_PORT    = int(os.getenv("RTU_PORT",    "4840"))
FILL_RATE_1 = float(os.getenv("FILL_RATE", "8"))
DRAIN_RATE  = float(os.getenv("DRAIN_RATE","1.5"))
FILL_RATE_2 = FILL_RATE_1 / 2
TICK        = 0.5   # simulation step in seconds

# Shared process state (updated by physics, read by RTU updater)
state = {
    "level":       500.0,
    "temperature": 22.5,
    "pressure":    1.013,
    "flow_rate":   45.0,
    "vibration":   0.8,
}


async def connect_plc(retries=40, delay=3):
    """Connect to OpenPLC with retries."""
    for i in range(retries):
        try:
            client = AsyncModbusTcpClient(PLC_IP, port=PLC_PORT)
            await client.connect()
            if client.connected:
                print(f"[SIM] Connected to OpenPLC at {PLC_IP}:{PLC_PORT}")
                return client
        except Exception:
            pass
        print(f"[SIM] Waiting for OpenPLC ({i+1}/{retries})...")
        await asyncio.sleep(delay)
    print("[SIM] ERROR: Could not connect to OpenPLC after retries")
    sys.exit(1)


async def update_rtu():
    """Periodically push process state to the OPC-UA RTU."""
    rtu_url = f"opc.tcp://{RTU_IP}:{RTU_PORT}/ot-lab/rtu/"
    while True:
        try:
            async with OpcuaClient(url=rtu_url) as client:
                root = client.nodes.root
                objects = await root.get_child(["0:Objects"])
                rtu = await objects.get_child(["2:RTU-001"])

                async def write_node(name, val):
                    node = await rtu.get_child([f"2:{name}"])
                    await node.write_value(val)

                while True:
                    s = state
                    await write_node("Temperature_TT101", round(s["temperature"], 2))
                    await write_node("Pressure_PT201",    round(s["pressure"],    4))
                    await write_node("FlowRate_FT301",    round(s["flow_rate"],   1))
                    await write_node("Level_LT401",       round(s["level"] / 10, 1))
                    await write_node("Vibration_VT501",   round(s["vibration"],   3))
                    await asyncio.sleep(2)
        except Exception as e:
            # RTU may not be ready yet — silently retry
            await asyncio.sleep(5)


async def run_physics(plc: AsyncModbusTcpClient):
    """Main physics loop — read pump state, update process, write sensors."""
    tick_n   = 0
    last_log = 0.0

    while True:
        # ── Read pump outputs from PLC ──────────────────────────
        p1, p2 = 0, 0
        try:
            r = await plc.read_holding_registers(1026, count=2, slave=1)  # %MW2/%MW3 at 1024+2/3
            if not r.isError():
                p1, p2 = r.registers[0], r.registers[1]
        except Exception:
            pass

        # ── Physics update ──────────────────────────────────────
        delta = -DRAIN_RATE * TICK
        if p1:
            delta += FILL_RATE_1 * TICK
        if p2:
            delta += FILL_RATE_2 * TICK
        state["level"] = max(0.0, min(1000.0, state["level"] + delta))

        # ── Derived sensor values ───────────────────────────────
        noise = math.sin(tick_n * 0.08) * 0.3
        state["flow_rate"]   = 45.0 + p1 * 20 + p2 * 10 + noise * 3
        state["pressure"]    = 1.013 + (state["level"] / 1000.0) * 0.3 + noise * 0.01
        state["temperature"] = 22.5 + (tick_n % 500) * 0.003 + noise * 0.4
        state["vibration"]   = 0.8  + p1 * 0.6 + p2 * 0.4 + abs(noise) * 0.2

        # ── Write sensor data to PLC (level + flow) ─────────────
        try:
            await plc.write_registers(
                1024,  # %MW0/%MW1 (tank_level, inlet_flow) at 1024+0/1
                [int(state["level"]), int(state["flow_rate"])],
                slave=1,
            )
        except Exception:
            pass

        # ── Console status every 10 s ───────────────────────────
        now = time.time()
        if now - last_log > 10:
            print(
                f"[SIM] Level={state['level']/10:.1f}%  "
                f"P1={'ON' if p1 else 'OFF'}  P2={'ON' if p2 else 'OFF'}  "
                f"Temp={state['temperature']:.1f}°C  Flow={state['flow_rate']:.1f} L/min"
            )
            last_log = now

        tick_n += 1
        await asyncio.sleep(TICK)


async def main():
    print("[SIM] ============================================")
    print(f"[SIM] OT Lab Process Simulator")
    print(f"[SIM] OpenPLC: {PLC_IP}:{PLC_PORT}")
    print(f"[SIM] RTU:     {RTU_IP}:{RTU_PORT}")
    print(f"[SIM] Fill rate: {FILL_RATE_1}/s  Drain: {DRAIN_RATE}/s")
    print("[SIM] ============================================")

    plc = await connect_plc()

    # Run RTU updater concurrently
    asyncio.create_task(update_rtu())

    # Run physics loop
    await run_physics(plc)


if __name__ == "__main__":
    asyncio.run(main())
