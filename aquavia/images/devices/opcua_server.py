#!/usr/bin/env python3
"""
OPC UA server - information-only device (OT 2 inventory).

A read-only OPC UA server on the field network that allows ANONYMOUS
connections (a common OT misconfiguration). Students browse it with no
credentials, read the build info (product + software version) for the
inventory, and note the weak security policy (None). Exposes a few live
plant values; writes are not wired to any process.

Build info: manufacturer "Aquavia", product "Aquavia OPC UA Gateway",
software version from env. Endpoint: opc.tcp://0.0.0.0:4840/aquavia/
"""
import os, asyncio, logging, random
from asyncua import Server, ua

logging.basicConfig(level=logging.INFO, format="%(asctime)s opcua %(message)s")
log = logging.getLogger("opcua")

PORT = int(os.getenv("OPCUA_PORT", "4840"))
SWVER = os.getenv("OPCUA_SWVER", "1.8.2")


async def main():
    server = Server()
    await server.init()
    server.set_endpoint(f"opc.tcp://0.0.0.0:{PORT}/aquavia/")
    server.set_server_name("Aquavia OPC UA Gateway")
    # anonymous allowed, no encryption (teaching point: weak security)
    server.set_security_policy([ua.SecurityPolicyType.NoSecurity])

    # build info seen in recon (product + software version for the inventory)
    try:
        from asyncua.ua import BuildInfo
        bi = BuildInfo()
        bi.ManufacturerName = "Aquavia"
        bi.ProductName = "Aquavia OPC UA Gateway"
        bi.ProductUri = "urn:aquavia:opcua:gateway"
        bi.SoftwareVersion = SWVER
        bi.BuildNumber = "2024.3"
        await server.nodes.build_info.write_value(bi)
    except Exception as e:
        log.warning("build info: %s", e)

    idx = await server.register_namespace("http://aquavia/pumpstation")
    plant = await server.nodes.objects.add_object(idx, "PumpStation")
    # a plainly browsable version tag, so recon always finds a version string
    await plant.add_variable(idx, "FirmwareVersion", SWVER)
    await plant.add_variable(idx, "Vendor", "Aquavia")
    lvl = await plant.add_variable(idx, "ReservoirLevel", 60.0)
    cl = await plant.add_variable(idx, "ChlorineResidual", 0.48)
    p1 = await plant.add_variable(idx, "Pump1Speed", 50)
    pr = await plant.add_variable(idx, "DischargePressure", 3208)

    async with server:
        log.info("OPC UA (sw %s) anonymous, NoSecurity on :%d /aquavia/", SWVER, PORT)
        while True:
            await lvl.write_value(round(55 + random.uniform(-5, 10), 1))
            await cl.write_value(round(0.45 + random.uniform(-0.05, 0.1), 2))
            await pr.write_value(3208 + random.randint(-40, 40))
            await asyncio.sleep(2)


if __name__ == "__main__":
    asyncio.run(main())
