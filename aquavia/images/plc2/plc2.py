#!/usr/bin/env python3
"""
Stadtwerke Aquavia - PLC 2: Reservoir level + chlorine dosing.

A light Python "PLC": a Modbus TCP server (pymodbus) with simple physics,
so the plant has a second controllable process on the field network.
Not OpenPLC - deliberately a different make, so the inventory exercise
(OT 2) finds more than one kind of PLC.

Physics (updated ~1 Hz):
  - Reservoir fills from the pump station inflow and drains with town demand.
  - Level drives the inflow valve (simple on/off around a setpoint).
  - A chlorine dosing pump holds a residual target; residual drifts toward
    the dose rate. Nothing here is authenticated - writes are accepted.

MODBUS MAP (slave id 1)
  Holding registers (r/w - setpoints/commands):
    HR0  level_setpoint     % x10   (default 750 = 75.0 %)
    HR1  dose_setpoint      mg/L x100 (default 50 = 0.50 mg/L)
    HR2  inflow_cmd         0/1 open inflow valve (auto unless forced)
    HR3  dose_pump_cmd      0/1 chlorine dosing pump
  Input registers (read-only - sensors):
    IR0  reservoir_level    % x10
    IR1  chlorine_residual  mg/L x100
    IR2  inflow_rate        L/s
    IR3  outflow_rate       L/s (town demand)
    IR4  dose_rate          mg/L x100 (actual)
    IR5  turbidity          NTU x100
  Discrete inputs (read-only - status):
    DI0  inflow_valve_open
    DI1  dose_pump_running
    DI2  level_low_alarm   (<20 %)
    DI3  level_high_alarm  (>95 %)
  Coil 0: master_enable (1 = plant auto-runs)

Device identity (FC43/14): vendor "Aquavia", product "AQ-RTU-200", fw given.
"""
import os, json, threading, time, random, logging
from pymodbus.datastore import ModbusSequentialDataBlock, ModbusSlaveContext, ModbusServerContext
from pymodbus.device import ModbusDeviceIdentification
from pymodbus.server import StartTcpServer


# pymodbus 3.6.9 waits for >= 9 bytes before it decodes a Modbus/TCP frame, so a
# request with no data (FC17 Report Slave ID: MBAP + function code = 8 bytes)
# is never answered and nmap's modbus-discover hangs. Accept 8-byte frames.
from pymodbus.message.socket import MessageSocket as _MS
_orig_decode = _MS.decode
def _decode_short_ok(self, data):
    if len(data) == 8 and int.from_bytes(data[4:6], "big") == 2:
        return 8, int.from_bytes(data[0:2], "big"), int(data[6]), data[7:8]
    return _orig_decode(self, data)
_MS.decode = _decode_short_ok

logging.basicConfig(level=logging.INFO, format="%(asctime)s plc2 %(message)s")
log = logging.getLogger("plc2")

FW = os.getenv("PLC2_FW", "1.4.2")
PORT = int(os.getenv("PLC2_PORT", "502"))

# data blocks: address 0-based. Give each 32 regs of headroom.
hr = ModbusSequentialDataBlock(0, [0] * 32)   # holding regs
ir = ModbusSequentialDataBlock(0, [0] * 32)   # input regs
di = ModbusSequentialDataBlock(0, [0] * 32)   # discrete inputs
co = ModbusSequentialDataBlock(0, [0] * 32)   # coils

store = ModbusSlaveContext(hr=hr, ir=ir, di=di, co=co, zero_mode=True)
context = ModbusServerContext(slaves=store, single=True)

# initial setpoints / state
store.setValues(3, 0, [750, 50, 1, 1])        # HR0..3
store.setValues(1, 0, [1])                    # coil 0 master_enable
_level = 600.0        # start at 60.0 %
_residual = 48.0      # 0.48 mg/L x100

# Process state survives a container restart/recreate (e.g. `./lab patch plc2`):
# a real reservoir does not jump back to 60 % because its RTU rebooted. The file
# lives on the plc2-state volume; `./lab reset` (down -v) wipes it.
STATE_FILE = os.getenv("PLC2_STATE", "/state/plc2.json")


def load_state():
    global _level, _residual
    try:
        with open(STATE_FILE) as fh:
            st = json.load(fh)
        _level = float(st["level"]); _residual = float(st["residual"])
        store.setValues(3, 0, [int(v) for v in st["hr"]][:4])
        store.setValues(1, 0, [int(st.get("enable", 1))])
        log.info("resumed process state: level %.1f %%, chlorine %.2f mg/L",
                 _level / 10, _residual / 100)
    except FileNotFoundError:
        pass
    except Exception as e:
        log.warning("state file unreadable, starting fresh: %s", e)


def save_state():
    try:
        tmp = STATE_FILE + ".tmp"
        with open(tmp, "w") as fh:
            json.dump({"level": _level, "residual": _residual,
                       "hr": store.getValues(3, 0, 4),
                       "enable": store.getValues(1, 0, 1)[0]}, fh)
        os.replace(tmp, STATE_FILE)
    except OSError:
        pass   # no volume mounted: run without persistence


def physics_loop():
    global _level, _residual
    while True:
        try:
            enable = store.getValues(1, 0, 1)[0]
            h = store.getValues(3, 0, 4)   # HR0..3
            level_sp, dose_sp, inflow_cmd, dose_cmd = h

            # town demand: slow diurnal-ish wobble, 8-14 L/s
            outflow = 8 + 3 * (1 + random.uniform(-1, 1)) + 2 * (time.time() % 60 > 30)
            outflow = max(4, min(16, outflow))

            # inflow valve: auto hysteresis around setpoint unless disabled
            valve_open = 0
            inflow = 0.0
            if enable:
                if _level < level_sp - 20:
                    valve_open = 1
                elif _level > level_sp + 20:
                    valve_open = 0
                else:
                    valve_open = store.getValues(2, 0, 1)[0]  # hold DI0
                if inflow_cmd == 0:
                    valve_open = 0
                inflow = 15.0 if valve_open else 0.0

            # integrate level (x10 %). tank ~ 1000 m3; crude gain.
            _level += (inflow - outflow) * 0.08
            _level = max(0.0, min(1000.0, _level))

            # chlorine: residual drifts toward dose_sp when dosing
            dosing = 1 if (enable and dose_cmd and _residual < dose_sp + 20) else 0
            target = dose_sp if dosing else max(0.0, _residual - 0.3)
            _residual += (target - _residual) * 0.05
            _residual = max(0.0, min(300.0, _residual))

            turbidity = int(20 + 60 * (1 if _level < 150 else 0) + random.uniform(0, 8))

            # write sensors (input regs)
            store.setValues(4, 0, [
                int(_level), int(_residual), int(inflow), int(outflow),
                int(dose_sp if dosing else 0), turbidity,
            ])
            # status (discrete inputs)
            store.setValues(2, 0, [
                valve_open, dosing, 1 if _level < 200 else 0, 1 if _level > 950 else 0,
            ])
            save_state()
        except Exception as e:  # keep the device alive for the lab
            log.warning("physics: %s", e)
        time.sleep(1.0)


def main():
    ident = ModbusDeviceIdentification()
    ident.VendorName = "Aquavia"
    ident.ProductCode = "AQ-RTU-200"
    ident.VendorUrl = "http://aquavia.example"
    ident.ProductName = "Aquavia Reservoir RTU"
    ident.ModelName = "AQ-RTU-200"
    ident.MajorMinorRevision = FW
    load_state()
    threading.Thread(target=physics_loop, daemon=True).start()
    log.info("PLC2 reservoir/chlorine on :%d (fw %s)", PORT, FW)
    StartTcpServer(context=context, identity=ident, address=("0.0.0.0", PORT))


if __name__ == "__main__":
    main()
