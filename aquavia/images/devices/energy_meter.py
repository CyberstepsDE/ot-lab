#!/usr/bin/env python3
"""
Modbus energy meter - information-only device (OT 2 inventory).

A Modbus TCP meter on the field network, like the ones that measure a
pump's power draw. It answers Modbus Read Device Identification (FC43/14)
with a vendor, product code and firmware, so students fingerprint it and
map "Janitza UMG 604 fw 2.1" to advisories. Read-only: live electrical
values in input registers, no control.

Identity (FC43): Janitza / UMG 604 / fw from env.
Input regs (x1000 where noted): IR0 voltage V, IR1 current A x100,
IR2 power kW x10, IR3 energy kWh, IR4 frequency Hz x100, IR5 power factor x100.
Listens on TCP 502.
"""
import os, threading, time, random, logging
from pymodbus.datastore import ModbusSequentialDataBlock, ModbusSlaveContext, ModbusServerContext
from pymodbus.device import ModbusDeviceIdentification
from pymodbus.server import StartTcpServer

logging.basicConfig(level=logging.INFO, format="%(asctime)s meter %(message)s")
log = logging.getLogger("meter")

PORT = int(os.getenv("METER_PORT", "502"))
FW = os.getenv("METER_FW", "2.1")

ir = ModbusSequentialDataBlock(0, [0] * 16)
store = ModbusSlaveContext(ir=ir, zero_mode=True)
context = ModbusServerContext(slaves=store, single=True)


def loop():
    while True:
        v = 400 + random.randint(-3, 3)
        a = int((22 + random.uniform(-1.5, 1.5)) * 100)
        kw = int((14 + random.uniform(-1, 1)) * 10)
        f = int((50 + random.uniform(-0.05, 0.05)) * 100)
        pf = int(0.92 * 100)
        store.setValues(4, 0, [v, a, kw, int(time.time() // 3600 % 65535), f, pf])
        time.sleep(2)


def main():
    ident = ModbusDeviceIdentification()
    ident.VendorName = "Janitza"
    ident.ProductCode = "UMG 604"
    ident.VendorUrl = "http://janitza.example"
    ident.ProductName = "UMG 604 Power Analyser"
    ident.ModelName = "UMG 604"
    ident.MajorMinorRevision = FW
    threading.Thread(target=loop, daemon=True).start()
    log.info("Janitza UMG 604 (fw %s) Modbus meter on :%d", FW, PORT)
    StartTcpServer(context=context, identity=ident, address=("0.0.0.0", PORT))


if __name__ == "__main__":
    main()
