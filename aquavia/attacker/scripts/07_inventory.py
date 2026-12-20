#!/usr/bin/env python3
"""
OT 2 — Aquavia asset inventory.

Sweeps the field network, identifies each device and pulls a vendor +
model + firmware where it can, then prints an inventory table. This is
the baseline for the OT 2 exercise ("you cannot protect what you don't
know"); students extend it (more protocols, map versions to CVEs).

What it does per host:
  - TCP probe the common OT ports (502 Modbus, 102 S7comm, 4840 OPC UA, 80 HTTP).
  - Modbus: Read Device Identification (FC43/14) -> vendor/product/firmware.
  - S7comm: COTP connect + Read SZL -> module order number.
  - OPC UA: connect anonymous, read build info / version node.
  - HTTP: Server header + <title> + a "Firmware" line.

Run:  python3 07_inventory.py            (sweeps 10.10.1.0/24)
      python3 07_inventory.py --net 10.10.1
"""
import os, sys, socket, argparse, struct, re, urllib.request
from concurrent.futures import ThreadPoolExecutor

OT_PORTS = {502: "Modbus", 102: "S7comm", 4840: "OPC UA", 80: "HTTP", 8080: "OpenPLC-web"}


def tcp_open(ip, port, t=0.4):
    try:
        s = socket.socket(); s.settimeout(t); s.connect((ip, port)); s.close(); return True
    except OSError:
        return False


def modbus_identify(ip):
    try:
        from pymodbus.client import ModbusTcpClient
        c = ModbusTcpClient(ip, port=502, timeout=2)
        if not c.connect():
            return None
        info = {}
        try:
            from pymodbus.mei_message import ReadDeviceInformationRequest
            r = c.execute(ReadDeviceInformationRequest(read_code=0x01, object_id=0x00))
            if hasattr(r, "information"):
                m = {0: "VendorName", 1: "ProductCode", 2: "Revision"}
                for k, v in r.information.items():
                    info[m.get(k, str(k))] = v.decode() if isinstance(v, bytes) else v
        except Exception:
            pass
        c.close()
        return info or {"note": "Modbus server (no device id)"}
    except Exception:
        return None


def http_banner(ip):
    try:
        req = urllib.request.Request(f"http://{ip}/", headers={"User-Agent": "otlab-inventory"})
        with urllib.request.urlopen(req, timeout=2) as r:
            body = r.read(2000).decode("latin-1", "ignore")
            server = r.headers.get("Server", "")
        title = (re.search(r"<title>(.*?)</title>", body, re.I) or [None, ""])[1]
        fw = (re.search(r"[Ff]irmware[^<:]*[:>]\s*<?b?>?\s*([0-9A-Za-z_.\-/ ]+)", body) or [None, ""])[1]
        return {"Server": server, "Title": title.strip(), "Firmware": fw.strip()}
    except Exception:
        return None


def s7_identify(ip):
    try:
        s = socket.socket(); s.settimeout(2); s.connect((ip, 102))
        cotp = b"\x03\x00\x00\x16\x11\xe0\x00\x00\x00\x01\x00\xc0\x01\x0a\xc1\x02\x01\x00\xc2\x02\x01\x02"
        s.send(cotp); s.recv(256)
        # setup communication
        setup = b"\x03\x00\x00\x19\x02\xf0\x80\x32\x01\x00\x00\x00\x00\x00\x08\x00\x00\xf0\x00\x00\x01\x00\x01\x00\xf0"
        s.send(setup); s.recv(256)
        # read SZL 0x001c
        szl = (b"\x03\x00\x00\x21\x02\xf0\x80\x32\x07\x00\x00\x00\x00\x00\x08\x00\x08\x00\x01\x12\x04\x11\x44"
               b"\x01\x00\xff\x09\x00\x04\x00\x1c\x00\x00")
        s.send(szl); data = s.recv(1024); s.close()
        text = data.decode("latin-1", "ignore")
        order = re.search(r"(6ES7[ 0-9A-Za-z\-]+)", text)
        fw = re.search(r"(V ?\d+\.\d+\.\d+)", text)
        out = {"S7-Module": order.group(1).strip() if order else "S7 device (identification served)"}
        if fw: out["S7-FW"] = fw.group(1).strip()
        return out
    except Exception:
        return None


def opcua_identify(ip):
    try:
        import asyncio
        from asyncua import Client

        async def go():
            async with Client(f"opc.tcp://{ip}:4840/aquavia/", timeout=3) as c:
                root = c.nodes.objects
                out = {}
                try:
                    bi = await c.nodes.server_build_info.read_value()
                    out["Product"] = bi.ProductName; out["SW"] = bi.SoftwareVersion
                except Exception:
                    pass
                return out or {"note": "OPC UA anonymous (NoSecurity)"}
        return asyncio.run(go())
    except Exception:
        return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--net", default=os.getenv("FIELD_NET", "10.10.1"))
    ap.add_argument("--all", action="store_true",
                    help="also list .1 (the lab's Docker gateway, not a plant device)")
    args = ap.parse_args()
    print(f"\nAquavia asset inventory - sweeping {args.net}.0/24\n" + "=" * 70, flush=True)

    # fast parallel host discovery (any OT port open)
    def live(host):
        ip = f"{args.net}.{host}"
        ports = [p for p in OT_PORTS if tcp_open(ip, p)]
        return (ip, ports) if ports else None

    with ThreadPoolExecutor(max_workers=64) as pool:
        # .1 is the Docker bridge gateway (the host running the lab, which
        # publishes OpenPLC's :8080). It is not a plant device, so skip it.
        first = 1 if args.all else 2
        hosts = [r for r in pool.map(live, range(first, 255)) if r]

    found = []
    for ip, ports in sorted(hosts):
        ident = {}
        if 502 in ports:
            ident.update(modbus_identify(ip) or {})
        if 102 in ports:
            ident.update(s7_identify(ip) or {})
        if 4840 in ports:
            ident.update(opcua_identify(ip) or {})
        if 80 in ports:
            ident.update(http_banner(ip) or {})
        found.append((ip, ports, ident))
        pr = ",".join(OT_PORTS.get(p, str(p)) for p in ports)
        desc = "  ".join(f"{k}={v}" for k, v in ident.items() if v)
        print(f"{ip:<14} [{pr}]\n               {desc}\n", flush=True)
    print("=" * 70)
    print(f"{len(found)} device(s) found. Next: map each vendor+firmware to CISA ICS / CVE advisories.")


if __name__ == "__main__":
    main()
