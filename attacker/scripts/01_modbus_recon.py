#!/usr/bin/env python3
"""
Lab 2 — Modbus Reconnaissance
Reads all holding registers from OpenPLC, decodes the register map,
and displays the live process state with no authentication required.

Run: python3 scripts/01_modbus_recon.py
     python3 scripts/01_modbus_recon.py --live   (continuous refresh)
"""
import os, sys, time, argparse
from pymodbus.client import ModbusTcpClient
from colorama import Fore, Style, init
init(autoreset=True)

PLC_IP   = os.getenv("PLC_IP",   "192.168.10.10")
PLC_PORT = int(os.getenv("PLC_PORT", "502"))

# OpenPLC %MW registers map to Modbus holding registers at offset 1024
# (MIN_16B_RANGE constant in OpenPLC modbus.cpp). %MW0=HR1024, %MW9=HR1033.
MB = 1024

REGISTER_MAP = [
    (0,  "tank_level",     "Process Input",  lambda v: f"{v/10:.1f}%  ({v}/1000)"),
    (1,  "inlet_flow",     "Process Input",  lambda v: f"{v} L/min"),
    (2,  "pump_1_cmd",     "PLC Output",     lambda v: f"{'ON ' if v else 'OFF'}"),
    (3,  "pump_2_cmd",     "PLC Output",     lambda v: f"{'ON (backup)' if v else 'OFF'}"),
    (4,  "alarm_high",     "PLC Output",     lambda v: f"{'⚠ ALARM' if v else 'OK'}"),
    (5,  "alarm_low",      "PLC Output",     lambda v: f"{'⚠ ALARM' if v else 'OK'}"),
    (6,  "setpoint_high",  "Config",         lambda v: f"{v}  ({v/10:.0f}%)"),
    (7,  "setpoint_low",   "Config",         lambda v: f"{v}  ({v/10:.0f}%)"),
    (8,  "emergency_stop", "Safety",         lambda v: f"{'⛔ ACTIVE' if v else 'OFF'}"),
    (9,  "scan_counter",   "Diagnostic",     lambda v: str(v)),
]

def read_and_print(client):
    r = client.read_holding_registers(MB, count=10, slave=1)
    if r.isError():
        print(f"{Fore.RED}[!] Read error: {r}{Style.RESET_ALL}")
        return
    regs = r.registers

    print(f"\n  {'Addr':<6} {'Name':<22} {'Type':<16} {'Raw':<7} {'Value'}")
    print(f"  {'-'*65}")
    for addr, name, rtype, decode in REGISTER_MAP:
        raw = regs[addr]
        val = decode(raw)
        # Colour dangerous conditions
        if addr == 8 and raw:            c = Fore.RED
        elif addr in (4,5) and raw:      c = Fore.RED
        elif addr in (2,3) and raw:      c = Fore.GREEN
        else:                            c = Fore.WHITE
        print(f"  {Fore.CYAN}HR{MB+addr:<4}{Style.RESET_ALL} {name:<22} {rtype:<16} {raw:<7} {c}{val}{Style.RESET_ALL}")

    # Read coils too
    coils = client.read_coils(0, count=4, slave=1)
    if not coils.isError():
        print(f"\n  Coils (FC1): {['OFF','ON'][coils.bits[0]]}  {['OFF','ON'][coils.bits[1]]}  "
              f"{['OFF','ON'][coils.bits[2]]}  {['OFF','ON'][coils.bits[3]]}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--live", action="store_true", help="Refresh every second")
    args = parser.parse_args()

    print(f"\n{Fore.CYAN}{'='*62}")
    print(f"  Modbus Reconnaissance  —  {PLC_IP}:{PLC_PORT}")
    print(f"{'='*62}{Style.RESET_ALL}")

    client = ModbusTcpClient(PLC_IP, port=PLC_PORT)
    if not client.connect():
        print(f"{Fore.RED}[!] Cannot connect to {PLC_IP}:{PLC_PORT}{Style.RESET_ALL}")
        sys.exit(1)
    print(f"{Fore.GREEN}[+] Connected — NO authentication required{Style.RESET_ALL}")

    if args.live:
        print("  Live mode — Ctrl+C to stop\n")
        try:
            while True:
                print("\033[H\033[J", end="")  # clear screen
                print(f"{Fore.CYAN}  Live PLC Monitor  —  {PLC_IP}:{PLC_PORT}  (Ctrl+C to stop){Style.RESET_ALL}")
                read_and_print(client)
                time.sleep(1)
        except KeyboardInterrupt:
            pass
    else:
        read_and_print(client)
        regs = client.read_holding_registers(MB, count=10, slave=1).registers
        print(f"\n{Fore.YELLOW}  Security observations:{Style.RESET_ALL}")
        print(f"  • Full register read with {Fore.RED}no credentials{Style.RESET_ALL}")
        print(f"  • Setpoints (HR6/HR7) are writable by any Modbus client")
        print(f"  • Emergency stop (HR8) is writable — write 1 to halt all pumps")
        print(f"  • Sensor data (HR0) is writable — attacker can spoof tank level")
        print(f"\n  Try: python3 scripts/02_modbus_attack.py")

    client.close()


if __name__ == "__main__":
    main()
