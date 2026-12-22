# OT 7 — Detect: write your own rules to catch the attacks

**Goal:** write Suricata rules that catch the OT attacks, test them against the
plant, and reach the hard cases — a man-in-the-middle whose writes look like the
HMI's, and a logic bomb that sends nothing on the network.

Verified 2026-12-21 on arm64 / Colima (live via `./lab rules` + `./lab replay`)
and offline (`suricata -r` against field captures). A 1-minute baseline of the
normal plant raises **none** of these rules.

## Where your rules go

```bash
$EDITOR aquavia/student-rules/local.rules     # your rules live here
./lab scenario ot7-monitor                     # sensors on
./lab rules                                    # reload the sensor + show parse errors / rule counts
./lab alerts clear
./lab replay overspeed                         # run an attack
./lab alerts                                   # did your rule fire?
```

`local.rules` is loaded next to the lab's `aquavia.rules`. Use sids
**9100001–9199999** so they never clash with the lab's (9000xxx). Variables
available: `$HMI` (10.10.1.5, 10.10.2.20), `$PLC_NET`, `$FIELD_NET`,
`$CONTROL_NET`, `$ENGINEERING` (10.10.2.30), `$FW_NAT` (10.10.1.2).

> **Addressing gotcha:** Suricata numbers Modbus registers **from 1**, the
> protocol from 0. On-wire HR 10 (pump 1 speed setpoint) is `address 11` in a
> `modbus:` keyword. Raw-byte rules (`content` / `byte_test`) use the wire value
> (10). Modbus/TCP offsets: byte 7 = function code, 8–9 = address, 10–11 = value.

## Exercise A — "Detect four attacks"

Write one rule each for stop, overspeed, replay and MITM. The idea per attack:

| Attack | Signal to key on |
|---|---|
| stop | FC5 write to coil 0 (value OFF), source **not** the HMI |
| overspeed | HR 10 value **> 100 %**, any source (`modbus: ... address 11, value >100`) |
| replay | a Modbus **write** from anyone **not** the HMI (content is identical to the real one — only the source differs) |
| mitm | HMI↔PLC packets arriving **routed** (IP `ttl:<64`): a copy forwarded by the attacker's kernel |

Example (overspeed and the MITM TTL rule):

```
alert modbus any any -> 10.10.1.10 502 (msg:"MINE pump 1 speed > 100%"; modbus: access write holding, address 11, value >100; sid:9100002; rev:1;)
alert tcp 10.10.1.5 any -> $PLC_NET 502 (msg:"MINE HMI->PLC routed (TTL<64): MITM"; ttl:<64; threshold: type limit, track by_src, count 1, seconds 60; sid:9100004; rev:1;)
```

Measured results (reference rules, run each `./lab replay`, then `./lab alerts`):
- stop → fires on the FC5 coil write from 10.10.1.2
- overspeed → fires on the > 100 % value
- replay → fires on the write from a non-HMI source
- mitm → the TTL rule fires (source still shows as the HMI 10.10.1.5), while the
  value/source Modbus rules stay silent — which is the point of the next part.

## Exercise B — "Catch the program upload"

A program upload is `POST /upload-program` on port 8080. Only the engineering
workstation (10.10.2.30) should ever do it. The sensor watches the IT/DMZ legs
for port 8080, so the real attacker address shows:

```
alert http ![$ENGINEERING,$FW_NAT] any -> $PLC_NET 8080 (msg:"MINE PLC program upload not from EWS"; flow: established, to_server; http.method; content:"POST"; http.uri; content:"/upload-program"; endswith; sid:9100011; rev:1;)
```

Measured: `./lab replay upload` → this rule fires with source **10.10.4.100**
(the attacker on IT), alongside the lab's built-in 9000151/9000152.

## Exercise C — "Hard: a rule the attacker cannot trivially dodge"

Two attacks defeat a rule that watches the *command*:

1. **MITM** — the write's source is the real HMI and Suricata's Modbus parser
   keeps the first (operator) copy of the frame, so a `value >100` rule is blind.
2. **OT 6 logic bomb** — it sends **nothing** on the network; the overspeed is
   in the PLC program itself.

Catch the **consequence**, not the command. Every second the HMI reads PLC 1's
input registers 1–22 (FC4, 44 data bytes, byte count `0x2c`). Pump 1 motor
temperature is IR 11 → data index 10 → byte offset 29 in the response. Alert when
it exceeds 80 °C, whatever caused it:

```
alert tcp 10.10.1.10 502 -> $HMI any (msg:"MINE pump 1 motor temp > 80 C"; flow: to_client, established; content:"|04 2c|"; offset:7; depth:2; byte_test:2,>,80,29; threshold: type limit, track by_dst, count 1, seconds 60; sid:9100021; rev:1;)
```

And an overspeed rule on the **raw packet** (sees the MITM-rewritten copy that
the Modbus parser discards):

```
alert tcp any any -> 10.10.1.10 502 (msg:"MINE raw FC6 HR10 > 100%"; flow: to_server, established; content:"|06 00 0a|"; offset:7; depth:3; byte_test:2,>,100,10; sid:9100023; rev:1;)
```

Measured (offline against captured sessions; 0 alerts on the baseline):

```
--- mitm.pcap:      TTL rule + raw-FC6 rule fire; motor-temp rule fires as the pump heats
--- bomb.pcap:      motor-temp rule fires (nothing on the wire except the HMI's own polls)
--- baseline.pcap:  0 alerts
```

The motor-temperature rule catches the OT 6 logic bomb that no command-watching
rule can see — this is where OT 6 (the program changed) and OT 7 (the plant
behaves wrong) meet. To dodge it the attacker must also forge the temperature,
which means changing the PLC program — and that is what the OT 6 integrity check
(`./lab program hash`) catches.

## Test rules offline against a capture

You do not need the live plant to iterate on rules. Capture once, then replay the
pcap through Suricata:

```bash
./lab capture-field 60 attack.pcap     # run attacks meanwhile (or reuse captures/*.pcap)
docker run --rm -v "$PWD/captures":/caps -v "$PWD/aquavia/student-rules":/r:ro \
  --entrypoint sh otlab/suricata:dev -c \
  'sed "/@AF_PACKET@/d;s#.*student/local.rules.*##" /etc/otlab/suricata.yaml.tmpl > /tmp/s.yaml;
   suricata -c /tmp/s.yaml -S /r/local.rules -k none -r /caps/attack.pcap -l /tmp/o >/dev/null 2>&1;
   cat /tmp/o/fast.log'
```

## Reference

Instructor solutions with the full reasoning:
`solutions/ot7/reference.rules` (in the private [**ot-lab-solutions**](https://github.com/CyberstepsDE/ot-lab-solutions)
repo, instructors only; sids
9100001–9100023). The lab's own always-on rules are
[`../aquavia/images/suricata/rules/aquavia.rules`](../aquavia/images/suricata/rules/aquavia.rules);
see the table in [ot3-suricata.md](ot3-suricata.md).

Restore: `./lab scenario default`.
