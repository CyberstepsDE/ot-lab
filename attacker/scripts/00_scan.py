#!/usr/bin/env python3
"""
Lab 1 — OT Network Reconnaissance
Discovers all devices on 192.168.10.0/24, identifies open ports,
and fingerprints OT protocols.

Run: python3 scripts/00_scan.py
"""
import socket
import os
import sys
from colorama import Fore, Style, init
init(autoreset=True)

SUBNET   = "192.168.10"
TIMEOUT  = 1.5

OT_PORTS = {
    502:   "Modbus TCP",
    102:   "Siemens S7comm",
    4840:  "OPC-UA",
    1881:  "FUXA SCADA",
    8080:  "OpenPLC Web IDE",
    44818: "EtherNet/IP",
    20000: "DNP3",
    47808: "BACnet/IP",
}

KNOWN_HOSTS = {
    "192.168.10.10":  ("OpenPLC",     [502, 8080]),
    "192.168.10.20":  ("Conpot",      [10201, 5020]),   # Conpot internal ports
    "192.168.10.30":  ("RTU",         [4840]),
    "192.168.10.40":  ("FUXA SCADA",  [1881]),
    "192.168.10.50":  ("Simulator",   []),
    "192.168.10.100": ("Attacker",    []),
}

def scan_port(ip, port):
    try:
        s = socket.socket()
        s.settimeout(TIMEOUT)
        result = s.connect_ex((ip, port))
        s.close()
        return result == 0
    except Exception:
        return False

def grab_banner(ip, port):
    try:
        s = socket.socket()
        s.settimeout(TIMEOUT)
        s.connect((ip, port))
        try:
            s.send(b"\r\n")
            banner = s.recv(256).decode(errors="replace").strip()
        except Exception:
            banner = ""
        s.close()
        return banner[:80]
    except Exception:
        return ""

def main():
    print(f"\n{Fore.CYAN}{'='*62}")
    print("  OT Network Scanner — 192.168.10.0/24")
    print(f"{'='*62}{Style.RESET_ALL}\n")

    found_devices = []

    for last, (role, ports) in KNOWN_HOSTS.items():
        ip = last
        # Quick alive check
        probe_port = ports[0] if ports else 80
        alive = scan_port(ip, probe_port)

        status_str = f"{Fore.GREEN}UP{Style.RESET_ALL}" if alive else f"{Fore.RED}DOWN{Style.RESET_ALL}"
        print(f"  {Fore.YELLOW}{ip}{Style.RESET_ALL}  [{status_str}]  {role}")

        if alive:
            found_devices.append(ip)

        for port in ports:
            open_ = scan_port(ip, port)
            svc   = OT_PORTS.get(port, "unknown")
            sym   = f"{Fore.GREEN}✓{Style.RESET_ALL}" if open_ else f"{Fore.RED}✗{Style.RESET_ALL}"
            print(f"    {sym} {port}/tcp  {svc}")
            if open_:
                banner = grab_banner(ip, port)
                if banner:
                    print(f"       {Fore.YELLOW}Banner: {banner[:60]}{Style.RESET_ALL}")

        if ports and alive:
            print()

    print(f"\n{Fore.CYAN}{'='*62}")
    print("  Key Security Observations")
    print(f"{'='*62}{Style.RESET_ALL}")
    print(f"""
  {Fore.RED}⚠  Modbus TCP (502):  NO authentication, NO encryption
  ⚠  S7comm (102):      NO authentication on most Siemens devices
  ⚠  OPC-UA (4840):     Anonymous access enabled (no security policy)
  ⚠  OpenPLC IDE (8080): Default credentials openplc/openplc
  {Style.RESET_ALL}
  Next steps:
    python3 scripts/01_modbus_recon.py   — read all PLC registers
    python3 scripts/03_s7_recon.py       — fingerprint Siemens device
    python3 scripts/04_opcua_recon.py    — browse OPC-UA anonymously
""")

if __name__ == "__main__":
    main()
