#!/usr/bin/env python3
"""
Lab 3 — Siemens S7 Reconnaissance
Uses python-snap7 to communicate with the Conpot S7 simulator.
Reads CPU info, system state, and data block contents.

Run: python3 scripts/03_s7_recon.py
"""
import os, sys
from colorama import Fore, Style, init
init(autoreset=True)

CONPOT_IP = os.getenv("CONPOT_IP", "192.168.10.20")
S7_PORT   = int(os.getenv("S7_PORT", "10201"))   # Conpot listens on 10201 internally

try:
    import snap7
    from snap7.client import Client as S7Client   # snap7 ≥1.0: snap7.client.Client
    from snap7.types import Areas
except ImportError:
    print(f"{Fore.RED}[!] python-snap7 not available{Style.RESET_ALL}")
    print("    Install: pip install python-snap7")
    print("\n    Alternative: use nmap for banner-only recon:")
    print(f"    nmap -p {S7_PORT} -sV {CONPOT_IP}")
    sys.exit(1)

DB1_LAYOUT = {
    0: ("chemical_level",  lambda v: f"{v}%"),
    1: ("dosing_pump",     lambda v: "ON" if v else "OFF"),
    2: ("mixing_motor",    lambda v: "ON" if v else "OFF"),
    3: ("ph_value",        lambda v: f"pH {v/10:.1f}"),
    4: ("target_ph",       lambda v: f"pH {v/10:.1f}"),
    5: ("emergency_stop",  lambda v: "ACTIVE" if v else "OFF"),
    6: ("alarm_low_chem",  lambda v: "ALARM" if v else "OK"),
    7: ("alarm_ph_out",    lambda v: "ALARM" if v else "OK"),
}


def main():
    print(f"\n{Fore.CYAN}{'='*62}")
    print(f"  S7 Reconnaissance  —  Conpot @ {CONPOT_IP}:{S7_PORT}")
    print(f"{'='*62}{Style.RESET_ALL}\n")

    client = S7Client()
    print(f"{Fore.YELLOW}[*] Connecting via S7comm (port {S7_PORT})...{Style.RESET_ALL}")
    try:
        client.connect(CONPOT_IP, 0, 1, S7_PORT)
        print(f"{Fore.GREEN}[+] Connected — no credentials required{Style.RESET_ALL}\n")
    except Exception as e:
        print(f"{Fore.RED}[!] Connection failed: {e}{Style.RESET_ALL}")
        print("    Is Conpot running?  docker compose ps")
        print(f"    Try banner grab:    curl -v telnet://192.168.10.20:{S7_PORT}")
        sys.exit(1)

    # ── CPU Information ────────────────────────────────────────
    print(f"{Fore.YELLOW}[*] Reading CPU information (like Siemens Step 7 ONLINE view):{Style.RESET_ALL}")
    try:
        info = client.get_cpu_info()
        fields = [
            ("Module type",  info.ModuleTypeName.decode(errors="replace").strip()),
            ("Serial #",     info.SerialNumber.decode(errors="replace").strip()),
            ("Plant ID",     info.PlantIdentification.decode(errors="replace").strip()),
            ("AS name",      info.ASName.decode(errors="replace").strip()),
            ("Module name",  info.ModuleName.decode(errors="replace").strip()),
            ("Copyright",    info.Copyright.decode(errors="replace").strip()),
        ]
        for label, val in fields:
            if val:
                print(f"    {label:<16} {Fore.GREEN}{val}{Style.RESET_ALL}")
    except Exception as e:
        print(f"  (CPU info not returned: {e})")

    # ── CPU State ──────────────────────────────────────────────
    print(f"\n{Fore.YELLOW}[*] CPU operating state:{Style.RESET_ALL}")
    try:
        state = client.get_cpu_state()
        state_map = {0: "Unknown", 1: "STOP", 2: "WARM RESTART", 3: "RUN"}
        state_str = state_map.get(state, str(state))
        colour = Fore.GREEN if state == 3 else Fore.RED
        print(f"    State: {colour}{state_str}{Style.RESET_ALL}")
    except Exception as e:
        print(f"  (not available: {e})")

    # ── Data Block 1 ───────────────────────────────────────────
    print(f"\n{Fore.YELLOW}[*] Reading DB1 (Chemical Dosing Station data):{Style.RESET_ALL}\n")
    try:
        raw  = bytearray(client.read_area(Areas.DB, 1, 0, 8))
        print(f"  Raw bytes: {' '.join(f'{b:02X}' for b in raw)}\n")
        print(f"  {'Offset':<8} {'Name':<20} {'Raw':<6} Decoded")
        print(f"  {'-'*50}")
        for offset, (name, decode) in DB1_LAYOUT.items():
            if offset < len(raw):
                v   = raw[offset]
                dec = decode(v)
                bad = ("ALARM" in dec or "ACTIVE" in dec)
                c   = Fore.RED if bad else Fore.WHITE
                print(f"  DBB{offset:<5} {name:<20} {v:<6} {c}{dec}{Style.RESET_ALL}")
    except Exception as e:
        print(f"  {Fore.RED}DB1 read failed: {e}{Style.RESET_ALL}")
        print("  Conpot may restrict data block access in its default template.")
        print("  CPU info + banner are still useful for fingerprinting.")

    client.disconnect()

    print(f"\n{Fore.YELLOW}  Security observations:{Style.RESET_ALL}")
    print("  • S7comm port 102 required NO authentication")
    print("  • CPU model, firmware version, plant name all disclosed")
    print("  • Data blocks readable — process state fully exposed")
    print("  • Possible write: client.write_area(Areas.DB, 1, 5, bytes([1]))")
    print("    would set emergency_stop=1 on a real device")
    print("\n  Real-world impact: Shodan regularly finds S7 PLCs exposed to internet")
    print("  with exactly these characteristics.\n")


if __name__ == "__main__":
    main()
