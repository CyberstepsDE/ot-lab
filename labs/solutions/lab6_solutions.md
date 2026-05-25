# Lab 6 Solutions — Denial of Service

## Task 6.1 — Baseline Measurement

Expected baseline response times:
```
Response times (ms): min=0.8  avg=1.4  max=3.2
```
Normal Modbus TCP round trip on a local Docker network: < 5ms.

## Task 6.2 — During DoS

During 20-thread flood:
```
  t= 5.0s  sent=  1240  rate= 248/s  PLC: RESPONDING
  t=10.0s  sent=  3890  rate= 389/s  PLC: RESPONDING
  t=15.0s  sent=  7100  rate= 473/s  PLC: NOT RESPONDING ← impact!
  t=20.0s  sent= 10200  rate= 510/s  PLC: NOT RESPONDING
```

Response times during attack (from second terminal):
```
Response: OK      12ms
Response: OK      45ms
Response: ERROR   2000ms  (timeout)
Response: ERROR   2000ms
```

FUXA SCADA: Shows "Communication Error" or last-known values depending on timeout configuration.

## Task 6.3 — 50 Threads

With 50 threads, PLC typically becomes non-responsive faster (~5s) and
the rate is higher (~800-1000 req/s). The Docker host's CPU becomes
the limiting factor at high thread counts.

## Task 6.4 — Post-Attack Recovery

After stopping the DoS, run:
```
HR0   tank_level    312     31.2%
HR2   pump_1_cmd    1       ON
HR9   scan_counter  28441   (continuing to count — PLC recovered)
```

PLC typically recovers within 1-2 seconds after flood stops.
The PLC holds its last known output state during the flood (pump stays ON or OFF as it was).

## Discussion Answers

1. **PLC holds last state:**
   When sensor writes stop arriving, the PLC continues its scan cycle with
   stale HR0 (tank level) values. If tank_level was last seen at 450 (45%),
   the PLC keeps pump_1=ON indefinitely. Real tank drains uncontrolled
   (drain rate 1.5/s) — tank empties while PLC thinks level is steady.

2. **IT vs OT DoS impact:**
   - IT web server: requests queue, users experience slowness, SLA impact
   - PLC: control loop disrupted, process runs without sensing/correction
   - Industrial processes have physical inertia — a pump running for 10 extra
     minutes can cause overflows, cavitation, or thermal damage
   - Recovery in IT: auto-scaling. Recovery in OT: operator walks to panel,
     switches to manual control — takes minutes.

3. **Rate limit setting:**
   HMI typical poll rate: 1 request/second (or every 500ms)
   With 3-4 HMI clients + simulator = ~10 legitimate Modbus requests/second
   Rate limit: allow 50 requests/second from known IPs, DROP all others

4. **VLAN segmentation:**
   If attacker is on a separate VLAN from the OT network:
   - Layer 2 broadcast traffic is isolated
   - Direct TCP connection to port 502 must pass through a firewall/router
   - Firewall can enforce source IP whitelist for port 502
   - DoS from outside VLAN requires routing, which can be rate-limited at L3

## iptables Commands (for PLC host — would need to run on OpenPLC container)

```bash
# Allow Modbus from known sources only
iptables -A INPUT -p tcp --dport 502 -s 192.168.10.50 -j ACCEPT   # simulator
iptables -A INPUT -p tcp --dport 502 -s 192.168.10.40 -j ACCEPT   # HMI
iptables -A INPUT -p tcp --dport 502 -j DROP                       # all others

# OR: rate limit all sources
iptables -A INPUT -p tcp --dport 502 -m limit --limit 100/s --limit-burst 200 -j ACCEPT
iptables -A INPUT -p tcp --dport 502 -j LOG --log-prefix "MODBUS RATE LIMIT: "
iptables -A INPUT -p tcp --dport 502 -j DROP
```
