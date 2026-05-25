#!/usr/bin/env python3
"""
Lab 4 — OPC-UA Anonymous Reconnaissance
Connects to the RTU OPC-UA server without any credentials,
browses the entire node hierarchy, and reads all sensor values.

Run: python3 scripts/04_opcua_recon.py
"""
import os, sys, asyncio
from colorama import Fore, Style, init
init(autoreset=True)

try:
    from asyncua import Client, ua
except ImportError:
    print("[!] asyncua not installed: pip install asyncua")
    sys.exit(1)

RTU_IP  = os.getenv("RTU_IP",  "192.168.10.30")
RTU_URL = f"opc.tcp://{RTU_IP}:4840/ot-lab/rtu/"


async def browse(node, depth=0):
    """Recursively browse all child nodes."""
    results = []
    try:
        children = await node.get_children()
        for child in children:
            name = (await child.read_browse_name()).Name
            nid  = str(child.nodeid)
            try:
                val = await child.read_value()
                if isinstance(val, float):
                    val_str = f"{val:.3f}"
                else:
                    val_str = str(val)
                results.append((depth, name, nid, val_str))
            except Exception:
                results.append((depth, name, nid, None))
                sub = await browse(child, depth + 1)
                results.extend(sub)
    except Exception:
        pass
    return results


async def main():
    print(f"\n{Fore.CYAN}{'='*62}")
    print(f"  OPC-UA Recon  —  RTU @ {RTU_URL}")
    print(f"{'='*62}{Style.RESET_ALL}\n")

    client = Client(RTU_URL)
    print(f"{Fore.YELLOW}[*] Connecting anonymously — no username, no password...{Style.RESET_ALL}")
    try:
        await client.connect()
    except Exception as e:
        print(f"{Fore.RED}[!] Connection failed: {e}{Style.RESET_ALL}")
        print("    Is the RTU container running?  docker compose ps")
        sys.exit(1)

    print(f"{Fore.GREEN}[+] Connected as Anonymous — no credentials needed{Style.RESET_ALL}\n")

    # ── Endpoint security info ─────────────────────────────────
    print(f"{Fore.YELLOW}[*] Server security configuration:{Style.RESET_ALL}")
    try:
        eps = await client.get_endpoints()
        for ep in eps:
            policy = ep.SecurityPolicyUri.split("#")[-1] if ep.SecurityPolicyUri else "None"
            mode   = str(ep.SecurityMode).split(".")[-1]
            print(f"    Policy: {Fore.RED}{policy:<20}{Style.RESET_ALL}  Mode: {Fore.RED}{mode}{Style.RESET_ALL}")
    except Exception as e:
        print(f"    ({e})")

    # ── Browse node tree ───────────────────────────────────────
    print(f"\n{Fore.YELLOW}[*] Browsing full node tree (anonymous):{Style.RESET_ALL}\n")
    root    = client.nodes.root
    objects = await root.get_child(["0:Objects"])
    nodes   = await browse(objects)

    for depth, name, nid, val in nodes:
        indent = "  " + "  " * depth
        if val is None:
            print(f"{indent}{Fore.CYAN}{name}{Style.RESET_ALL}")
        else:
            print(f"{indent}{name:<28} = {Fore.GREEN}{val}{Style.RESET_ALL}")

    # ── Targeted sensor read ───────────────────────────────────
    print(f"\n{Fore.YELLOW}[*] Direct sensor reads:{Style.RESET_ALL}")
    SENSORS = [
        "Temperature_TT101",
        "Pressure_PT201",
        "FlowRate_FT301",
        "Level_LT401",
        "Vibration_VT501",
        "Status_ST601",
    ]
    STATUS_TEXT = {0: "OK", 1: "WARNING", 2: "ALARM"}
    try:
        rtu = await objects.get_child(["2:RTU-001"])
        for s in SENSORS:
            node = await rtu.get_child([f"2:{s}"])
            val  = await node.read_value()
            if s == "Status_ST601":
                label = STATUS_TEXT.get(int(val), str(val))
                color = Fore.RED if int(val) > 0 else Fore.GREEN
            else:
                label = str(round(val, 3))
                color = Fore.WHITE
            print(f"    {s:<28} = {color}{label}{Style.RESET_ALL}")
    except Exception as e:
        print(f"    Error: {e}")

    await client.disconnect()

    print(f"\n{Fore.RED}  ⚠  All data read with ZERO credentials")
    print(f"  ⚠  All nodes are also WRITABLE anonymously")
    print(f"{Style.RESET_ALL}")
    print("  Try: python3 scripts/05_opcua_attack.py")


if __name__ == "__main__":
    asyncio.run(main())
