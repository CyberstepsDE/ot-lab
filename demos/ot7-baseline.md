# OT 7 — Baseline: what "normal" looks like on the plant network

**Goal:** before you can spot an attack you must know normal. Capture the field
network for a few minutes with the plant running untouched, then summarise who
talks to whom, which Modbus function codes, and which registers — the reference
every later capture is compared against.

Verified 2026-12-21 on arm64 / Colima, scenario `default`/`ot7-monitor`.

## Turn the sensors on and capture a baseline

```bash
./lab scenario ot7-monitor      # Suricata + Zeek sensors on (plant unchanged)
./lab baseline 2                # capture the field bridge for 2 minutes, then summarise
```

`./lab baseline` captures the **field bridge** (so it sees the HMI↔PLC unicast
Modbus, not just broadcasts), writes `captures/baseline-*.pcap`, and prints a
summary. Real output (1-minute run):

```
=== baseline-20261221-174316.pcap: 1942 packets, 58 s ===

WHO TALKS TO WHOM (client -> server, packets both ways, new connections)
     590 pkts    0 conns  10.10.1.5 (HMI (field NIC))        -> 10.10.1.10 (PLC 1 pump station)  tcp/502
     550 pkts   55 conns  10.10.1.2 (firewall (NAT: ...))    -> 10.10.1.10 (PLC 1 pump station)  tcp/502
     472 pkts    0 conns  10.10.1.5 (HMI (field NIC))        -> 10.10.1.11 (PLC 2 reservoir)     tcp/502
     330 pkts   33 conns  10.10.1.2 (firewall (NAT: ...))    -> 10.10.1.11 (PLC 2 reservoir)     tcp/502

MODBUS FUNCTION CODES (requests)
      59  10.10.1.5    -> 10.10.1.10   FC1   read coils
      59  10.10.1.5    -> 10.10.1.10   FC2   read discrete inputs
      59  10.10.1.5    -> 10.10.1.10   FC3   read holding registers
      59  10.10.1.5    -> 10.10.1.10   FC4   read input registers
      ... (10.10.1.5 also polls PLC 2; 10.10.1.2 = historian, routed in)

REGISTERS TOUCHED (protocol addresses from 0; range = start..start+count-1)
      59  10.10.1.5    -> 10.10.1.10   FC3   hr 10..20
      59  10.10.1.5    -> 10.10.1.10   FC4   ir 1..22
      ...

WRITES WITH VALUES
  (none - nobody changed anything)
```

Read it as a plant profile:
- **Two clients talk Modbus, nobody else.** The HMI (10.10.1.5) **polls** both
  PLCs about once a second (one long-lived connection → `0 conns` of new SYNs).
  The historian, routed in through the firewall (source 10.10.1.2), reads a few
  registers on a new connection each time.
- **Reads only.** Every function code is a read (FC1–FC4). **No writes at all**
  in steady state — the operator is not changing setpoints right now.
- **A fixed set of registers.** HR 10/20 (setpoints), IR 1–22 (sensors),
  coils 0–8, discrete inputs. Nothing else is touched.

That is the whole normal conversation. Anything an attack adds — a new talker, a
write, a new function code, an out-of-range value — stands out against it.

> Addressing: the summary prints **protocol** addresses (from 0), matching the
> PLC program. Suricata numbers Modbus registers from 1, so HR 10 is "address
> 11" in the IDS rules.

## Compare a later capture against the baseline

Capture again while something happens, then diff:

```bash
./lab capture-field 60 attack.pcap      # in one terminal; run an attack meanwhile
./lab baseline --compare attack.pcap baseline-20261221-174316.pcap
```

`--compare` prints only what the new capture has that the baseline does not.
Real output from a capture taken during `./lab replay stop/overspeed/replay`:

```
=== NOT IN THE BASELINE (everything below is new behaviour) ===
  new function code    x2     10.10.1.2 -> 10.10.1.10  FC5 WRITE single coil
  new function code    x4     10.10.1.2 -> 10.10.1.10  FC6 WRITE single register
  new register access  x2     10.10.1.2 -> 10.10.1.10  FC5 coil 0
  new register access  x4     10.10.1.2 -> 10.10.1.10  FC6 hr 10
  write                x1     10.10.1.2 -> 10.10.1.10  FC5 coil 0 = 0
  write                x1     10.10.1.2 -> 10.10.1.10  FC5 coil 0 = 1
  write                x1     10.10.1.2 -> 10.10.1.10  FC6 hr 10 = 9999
  write                x2     10.10.1.2 -> 10.10.1.10  FC6 hr 10 = 70
```
(recon reads show up too, as new FC1–FC4 accesses from 10.10.1.2.)

The attacker shows up as **writes that are not in the baseline** — a function
code the plant never uses from a host that only ever reads. You can also open
`captures/*.pcap` in Wireshark (filter `modbus` or `tcp.port==502`).

Next: [ot7-read-the-attacks.md](ot7-read-the-attacks.md) (replay each attack and
read it in the logs), [ot7-detect.md](ot7-detect.md) (write detection rules).
