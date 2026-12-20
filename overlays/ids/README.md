# IDS overlay (deprecated)

Superseded by the built-in Aquavia sensor: `aquavia/images/suricata`, turned on
with `./lab scenario ot7-monitor` (or `ot3-hardened`), alerts via `./lab alerts`.
See [demos/ot3-suricata.md](../../demos/ot3-suricata.md).

The text below is the old LabShock-era sketch, kept for reference only.

# IDS Overlay — Suricata

This overlay adds a Suricata intrusion detection sensor to any lab. It passively mirrors traffic from the `ot_network` bridge and alerts on Modbus anomalies.

## What it does

- Listens on the `ot_network` Docker bridge in promiscuous mode
- Applies custom Suricata rules for OT/ICS threats:
  - Modbus write to coil (potential pump stop attack)
  - Modbus write register with extreme value (overspeed)
  - High connection rate to port 502 (DoS indicator)
  - Unexpected source IP accessing port 502
- Writes alerts to `fast.log` and `eve.json` (JSON, ECS-compatible)

## Usage

```bash
# From the lab directory (e.g. labs/pump-station):
docker compose -f docker-compose.yml -f ../../overlays/ids/docker-compose.ids.yml up -d

# Tail Suricata alerts
docker logs -f suricata

# Or watch eve.json
docker exec suricata tail -f /var/log/suricata/eve.json | jq '.alert'
```

## Compose snippet to add

```yaml
# overlays/ids/docker-compose.ids.yml
services:
  suricata:
    image: jasonish/suricata:latest
    container_name: suricata
    network_mode: host
    cap_add: [NET_ADMIN, SYS_NICE]
    volumes:
      - ./rules:/etc/suricata/rules/local
      - suricata-logs:/var/log/suricata
    command: -i ot_network --set af-packet.0.cluster-id=99

volumes:
  suricata-logs:
```

## Files to create

```
overlays/ids/
├── README.md                  (this file)
├── docker-compose.ids.yml     (Suricata service definition)
└── rules/
    └── ot-modbus.rules        (custom Modbus IDS rules)
```

## Sample Suricata rules for Modbus

```
# Alert on any Modbus write coil (FC05) — potential emergency stop
alert tcp any any -> 192.168.2.0/24 502 (msg:"OT Modbus Write Coil FC05"; content:"|00 05|"; offset:7; depth:2; sid:9000001; rev:1;)

# Alert on Modbus write single register (FC06) — potential setpoint tampering
alert tcp any any -> 192.168.2.0/24 502 (msg:"OT Modbus Write Register FC06"; content:"|00 06|"; offset:7; depth:2; sid:9000002; rev:1;)

# Alert on high-rate connections to port 502 — potential DoS
alert tcp any any -> 192.168.2.0/24 502 (msg:"OT Modbus High Connection Rate"; threshold:type both,track by_src,count 50,seconds 1; sid:9000003; rev:1;)
```

## Pairing with ELK

Forward `eve.json` to Logstash for dashboard visualisation. See `../elk/README.md`.
