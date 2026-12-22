#!/usr/bin/env python3
"""
Aquavia OT 7 - summarise a field-network capture: who talks to whom, which
Modbus function codes, which registers. Used by `./lab baseline`.

  baseline_summary.py capture.pcap                  # summary
  baseline_summary.py attack.pcap --compare base.pcap   # only what is NEW
                                                     # compared to the baseline

Runs inside the lab's attacker image (needs scapy). Register addresses are
protocol addresses, numbered from 0 (HR 10 = pump 1 speed setpoint).
"""
import sys, struct, argparse
from collections import Counter, defaultdict

try:
    from scapy.all import PcapReader, IP, TCP, UDP, ARP, ICMP
except ImportError:
    sys.exit("needs scapy (run it via ./lab baseline, inside the attacker image)")

FC = {1: "read coils", 2: "read discrete inputs", 3: "read holding registers",
      4: "read input registers", 5: "WRITE single coil", 6: "WRITE single register",
      15: "WRITE multiple coils", 16: "WRITE multiple registers",
      17: "report server id", 22: "MASK WRITE register",
      23: "READ/WRITE multiple registers", 43: "device identification"}
KIND = {1: "coil", 2: "di", 3: "hr", 4: "ir", 5: "coil", 6: "hr", 15: "coil",
        16: "hr", 22: "hr", 23: "hr"}
SERVER_PORTS = {502, 8080, 102, 80, 4840, 1881, 8086, 8000}
NAMES = {"10.10.1.1": "lab host / docker gw", "10.10.1.2": "firewall (NAT: routed-in from IT/DMZ/control)",
         "10.10.1.5": "HMI (field NIC)", "10.10.1.10": "PLC 1 pump station", "10.10.1.11": "PLC 2 reservoir",
         "10.10.1.20": "S7-1200", "10.10.1.21": "energy meter", "10.10.1.22": "OPC UA server",
         "10.10.1.23": "camera", "10.10.1.24": "UPS", "10.10.1.100": "attacker (insider NIC)",
         "10.10.2.20": "HMI (control NIC)", "10.10.2.30": "EWS"}


def name(ip):
    return f"{ip} ({NAMES[ip]})" if ip in NAMES else ip


def adus(payload):
    """split a TCP payload into Modbus/TCP ADUs (several can share a segment)"""
    i = 0
    while len(payload) - i >= 8:
        tid, proto, ln, unit = struct.unpack(">HHHB", payload[i:i + 7])
        if proto != 0 or ln < 2 or ln > 260:
            return
        yield tid, unit, payload[i + 7:i + 6 + ln]
        i += 6 + ln


def summarise(path):
    s = {"talk": Counter(), "conns": Counter(), "fc": Counter(), "regs": Counter(), "writes": Counter(),
         "other": Counter(), "http": Counter(), "t0": None, "t1": None, "pkts": 0}
    for p in PcapReader(path):
        s["pkts"] += 1
        t = float(p.time)
        s["t0"] = t if s["t0"] is None else s["t0"]; s["t1"] = t
        if ARP in p:
            s["other"][f"ARP {'reply' if p[ARP].op == 2 else 'request'} {p[ARP].psrc} is-at/asks {p[ARP].hwsrc}"] += 1
            continue
        if IP not in p:
            continue
        src, dst = p[IP].src, p[IP].dst
        if TCP in p:
            tcp = p[TCP]
            if tcp.sport in SERVER_PORTS and tcp.dport not in SERVER_PORTS:
                key = (dst, src, f"tcp/{tcp.sport}")                  # a reply
            else:
                key = (src, dst, f"tcp/{tcp.dport}")
            s["talk"][key] += 1
            if tcp.flags & 0x02 and not tcp.flags & 0x10:            # SYN: a new connection
                s["conns"][key] += 1
            data = bytes(tcp.payload)
            if tcp.dport == 502 and data:
                for tid, unit, pdu in adus(data):
                    fc = pdu[0]
                    s["fc"][(src, dst, fc)] += 1
                    if fc in (1, 2, 3, 4, 5, 6, 15, 16, 22, 23) and len(pdu) >= 5:
                        addr, q = struct.unpack(">HH", pdu[1:5])
                        if fc in (5, 6, 22):
                            val = q if fc == 6 else (int(q == 0xFF00) if fc == 5 else None)
                            s["regs"][(src, dst, fc, KIND[fc], addr, 1)] += 1
                            if val is not None:
                                s["writes"][(src, dst, fc, KIND[fc], addr, val)] += 1
                        else:
                            s["regs"][(src, dst, fc, KIND[fc], addr, q)] += 1
                            if fc == 16 and len(pdu) >= 6 + 2 * q:
                                vals = struct.unpack(f">{q}H", pdu[6:6 + 2 * q])
                                s["writes"][(src, dst, fc, "hr", addr, ",".join(map(str, vals)))] += 1
            if tcp.dport == 8080 and data[:5] in (b"GET /", b"POST "):
                line = data.split(b"\r\n", 1)[0].decode(errors="replace")
                s["http"][(src, dst, " ".join(line.split()[:2]))] += 1
        elif UDP in p:
            s["talk"][(src, dst, f"udp/{p[UDP].dport}")] += 1
        elif ICMP in p:
            s["other"][f"ICMP {src} -> {dst} type {p[ICMP].type}"] += 1
    return s


def show(s, title):
    dur = (s["t1"] - s["t0"]) if s["t0"] else 0
    print(f"=== {title}: {s['pkts']} packets, {dur:.0f} s ===\n")
    print("WHO TALKS TO WHOM (client -> server, packets both ways, new connections)")
    for (a, b, port), n in sorted(s["talk"].items(), key=lambda x: -x[1]):
        print(f"  {n:6d} pkts {s['conns'][(a, b, port)]:4d} conns  {name(a):<46} -> {name(b)}  {port}")
    print("\nMODBUS FUNCTION CODES (requests)")
    for (a, b, fc), n in sorted(s["fc"].items()):
        print(f"  {n:6d}  {a:<12} -> {b:<12} FC{fc:<3d} {FC.get(fc, '?')}")
    print("\nREGISTERS TOUCHED (protocol addresses from 0; range = start..start+count-1)")
    for (a, b, fc, kind, addr, q), n in sorted(s["regs"].items()):
        rng = f"{addr}" if q == 1 else f"{addr}..{addr + q - 1}"
        print(f"  {n:6d}  {a:<12} -> {b:<12} FC{fc:<3d} {kind} {rng}")
    print("\nWRITES WITH VALUES")
    if not s["writes"]:
        print("  (none - nobody changed anything)")
    for (a, b, fc, kind, addr, v), n in sorted(s["writes"].items(), key=lambda x: str(x)):
        print(f"  {n:6d}  {a:<12} -> {b:<12} FC{fc:<3d} {kind} {addr} = {v}")
    if s["http"]:
        print("\nPLC WEB (port 8080) REQUESTS")
        for (a, b, req), n in sorted(s["http"].items()):
            print(f"  {n:6d}  {a:<12} -> {b:<12} {req}")
    if s["other"]:
        print("\nOTHER (ARP / ICMP)")
        for k, n in sorted(s["other"].items(), key=lambda x: -x[1])[:15]:
            print(f"  {n:6d}  {k}")


def fmt(key, k):
    if key == "talk":
        return f"{name(k[0])} -> {name(k[1])} {k[2]}"
    if key == "fc":
        return f"{k[0]} -> {k[1]}  FC{k[2]} {FC.get(k[2], '?')}"
    if key == "regs":
        a, b, fc, kind, addr, q = k
        return f"{a} -> {b}  FC{fc} {kind} {addr if q == 1 else f'{addr}..{addr + q - 1}'}"
    if key == "writes":
        a, b, fc, kind, addr, v = k
        return f"{a} -> {b}  FC{fc} {kind} {addr} = {v}"
    if key == "http":
        return f"{k[0]} -> {k[1]}  {k[2]}"
    return str(k)


def compare(new, base):
    print("=== NOT IN THE BASELINE (everything below is new behaviour) ===\n")
    found = False
    for key, label in (("talk", "new conversation"), ("fc", "new function code"),
                       ("regs", "new register access"), ("writes", "write"),
                       ("http", "PLC web request"), ("other", "ARP/ICMP")):
        for k, n in sorted(new[key].items(), key=lambda x: str(x)):
            if k not in base[key]:
                found = True
                print(f"  {label:<20} x{n:<5d} {fmt(key, k)}")
    if not found:
        print("  nothing new - traffic matches the baseline")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pcap")
    ap.add_argument("--compare", metavar="BASELINE_PCAP")
    a = ap.parse_args()
    s = summarise(a.pcap)
    if a.compare:
        compare(s, summarise(a.compare))
    else:
        show(s, a.pcap.rsplit("/", 1)[-1])


if __name__ == "__main__":
    main()
