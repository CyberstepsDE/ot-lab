#!/usr/bin/env python3
"""
Lab 1 — Modbus Reconnaissance: Oil & Gas Pump Station
Reads all register types from OpenPLC with no authentication required.
Demonstrates the complete lack of security in default Modbus deployments.

Run: python3 scripts/01_recon.py
     python3 scripts/01_recon.py --live
"""
import os, sys, time, argparse
from pymodbus.client import ModbusTcpClient
from colorama import Fore, Style, init
init(autoreset=True)

PLC_IP   = os.getenv("PLC_IP",   "192.168.2.10")
PLC_PORT = int(os.getenv("PLC_PORT", "502"))

def read_and_print(client):
    # Read all register types
    coils = client.read_coils(0, count=16, slave=1)
    di    = client.read_discrete_inputs(0, count=16, slave=1)
    ir    = client.read_input_registers(0, count=24, slave=1)
    hr    = client.read_holding_registers(0, count=24, slave=1)

    if any(r.isError() for r in [coils, di, ir, hr]):
        print(f"{Fore.RED}[!] Read error — is PLC up?{Style.RESET_ALL}")
        return

    c  = coils.bits
    d  = di.bits
    i  = ir.registers
    h  = hr.registers

    # ── Pump Status ──────────────────────────────────────────────────────────
    print(f"\n  {Fore.CYAN}{'─'*62}{Style.RESET_ALL}")
    print(f"  {Fore.CYAN}  PUMP STATUS{Style.RESET_ALL}")
    print(f"  {Fore.CYAN}{'─'*62}{Style.RESET_ALL}")

    def pump_line(name, coil_idx, di_idx, speed_ir, speed_hr, v1, v2, v3):
        running  = c[coil_idx]
        working  = d[di_idx]
        spd_out  = i[speed_ir]
        spd_in   = h[speed_hr]
        color    = Fore.GREEN if running else Fore.RED
        valves   = f"V1={'O' if d[v1] else 'C'} V2={'O' if d[v2] else 'C'} V3={'O' if d[v3] else 'C'}"
        print(f"  {name:<12} {color}{'RUNNING' if running else 'STOPPED':<10}{Style.RESET_ALL}"
              f"  Speed: {spd_out:>4}% (set:{spd_in})  {valves}")

    pump_line("Pump 1",  0, 0, 10, 10, 1, 2, 3)
    pump_line("Pump 2",  8, 8, 20, 20, 9, 10, 11)

    # ── Process Values ───────────────────────────────────────────────────────
    print(f"\n  {Fore.CYAN}{'─'*62}{Style.RESET_ALL}")
    print(f"  {Fore.CYAN}  PROCESS VALUES  (read-only, computed by PLC){Style.RESET_ALL}")
    print(f"  {Fore.CYAN}{'─'*62}{Style.RESET_ALL}")
    print(f"  {'Register':<12} {'Variable':<22} {'Value'}")
    print(f"  {'-'*50}")

    process = [
        ("IR[1]",  "pressure_in",    i[1],  "kPa"),
        ("IR[2]",  "pressure_out",   i[2],  "kPa"),
        ("IR[3]",  "flow_rate_in",   i[3],  "m³/h"),
        ("IR[4]",  "flow_rate_out",  i[4],  "m³/h"),
        ("IR[5]",  "temp_in",        i[5],  "°C"),
        ("IR[6]",  "temp_out",       i[6],  "°C"),
    ]
    for reg, name, val, unit in process:
        print(f"  {Fore.CYAN}{reg:<12}{Style.RESET_ALL} {name:<22} {val} {unit}")

    # ── Writable Attack Surface ──────────────────────────────────────────────
    print(f"\n  {Fore.CYAN}{'─'*62}{Style.RESET_ALL}")
    print(f"  {Fore.YELLOW}  ATTACK SURFACE  (writable with no credentials){Style.RESET_ALL}")
    print(f"  {Fore.CYAN}{'─'*62}{Style.RESET_ALL}")
    print(f"  {'Register':<12} {'Variable':<22} {'Current':<10} {'Impact'}")
    print(f"  {'-'*62}")
    writable = [
        ("Coil[0]",  "pump1_start",    str(c[0]),          "Write False → stop pump 1"),
        ("Coil[8]",  "pump2_start",    str(c[8]),          "Write False → stop pump 2"),
        ("HR[10]",   "pump1_speed_in", str(h[10]),         "Write 9999 → overspeed pump 1"),
        ("HR[20]",   "pump2_speed_in", str(h[20]),         "Write 9999 → overspeed pump 2"),
    ]
    for reg, name, cur, impact in writable:
        print(f"  {Fore.RED}{reg:<12}{Style.RESET_ALL} {name:<22} {cur:<10} {impact}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--live", action="store_true", help="Refresh every second")
    args = parser.parse_args()

    print(f"\n{Fore.CYAN}{'='*62}")
    print(f"  Modbus Recon — Pump Station  {PLC_IP}:{PLC_PORT}")
    print(f"{'='*62}{Style.RESET_ALL}")

    client = ModbusTcpClient(PLC_IP, port=PLC_PORT)
    if not client.connect():
        print(f"{Fore.RED}[!] Cannot connect to {PLC_IP}:{PLC_PORT}{Style.RESET_ALL}")
        sys.exit(1)
    print(f"{Fore.GREEN}[+] Connected — NO authentication required{Style.RESET_ALL}")

    if args.live:
        try:
            while True:
                print("\033[H\033[J", end="")
                print(f"{Fore.CYAN}  Live Monitor — {PLC_IP}:{PLC_PORT}  (Ctrl+C to stop){Style.RESET_ALL}")
                read_and_print(client)
                time.sleep(1)
        except KeyboardInterrupt:
            pass
    else:
        read_and_print(client)
        print(f"\n{Fore.YELLOW}  Next steps:{Style.RESET_ALL}")
        print(f"  • python3 scripts/02_stop_pumps.py   — emergency stop attack")
        print(f"  • python3 scripts/03_overspeed.py    — overspeed attack")
        print(f"  • python3 scripts/05_mitm.py         — ARP spoof + intercept\n")

    client.close()


if __name__ == "__main__":
    main()
