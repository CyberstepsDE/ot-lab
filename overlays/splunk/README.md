# Splunk Overlay — Splunk Enterprise (Free License)

This overlay adds Splunk Enterprise (free tier, up to 500 MB/day ingest) to any lab. It ingests Suricata EVE JSON and provides OT-specific searches and dashboards using the Splunk Add-on for ICS/SCADA.

## What it does

- Runs Splunk Enterprise single-instance
- Monitors Suricata `eve.json` via Universal Forwarder or direct file monitor
- Provides SPL searches for common OT attack patterns
- Free license supports 500 MB/day — sufficient for lab exercises

## Stack

| Component       | Image                        | Port  |
|-----------------|------------------------------|-------|
| Splunk          | splunk/splunk:latest         | 8000  |
| (optional) UF  | splunk/universalforwarder    | 9997  |

## Usage

```bash
# Start the lab and IDS first
cd labs/pump-station
docker compose -f docker-compose.yml \
               -f ../../overlays/ids/docker-compose.ids.yml up -d

# Start Splunk
docker compose -f ../../overlays/splunk/docker-compose.splunk.yml up -d

# Open Splunk Web
open http://localhost:8000

# Default credentials (change immediately in any non-lab use)
# Username: admin   Password: changeme123
```

## Compose snippet

```yaml
# overlays/splunk/docker-compose.splunk.yml
services:
  splunk:
    image: splunk/splunk:latest
    container_name: splunk
    environment:
      SPLUNK_START_ARGS: "--accept-license"
      SPLUNK_PASSWORD: "changeme123"
    ports:
      - "8000:8000"
      - "9997:9997"
    volumes:
      - splunk-data:/opt/splunk/var
      - suricata-logs:/var/log/suricata:ro
      - ./inputs.conf:/opt/splunk/etc/system/local/inputs.conf:ro

volumes:
  splunk-data:
  suricata-logs:
    external: true
```

## inputs.conf

```ini
[monitor:///var/log/suricata/eve.json]
index = ot_security
sourcetype = suricata
```

## Useful SPL Searches

```spl
-- All IDS alerts, newest first
index=ot_security sourcetype=suricata event_type=alert
| table _time, alert.signature, src_ip, dest_ip, alert.severity
| sort -_time

-- Modbus write commands (potential attacks)
index=ot_security sourcetype=suricata
  (alert.signature="*FC05*" OR alert.signature="*FC06*" OR alert.signature="*Write*")
| timechart count by alert.signature

-- Top source IPs targeting port 502
index=ot_security sourcetype=suricata dest_port=502
| stats count by src_ip
| sort -count

-- DoS indicator: >50 connections per minute from same source
index=ot_security sourcetype=suricata dest_port=502
| bucket _time span=1m
| stats count by _time, src_ip
| where count > 50
```

## Splunk Add-ons for OT

- [Splunk Add-on for ICS/SCADA](https://splunkbase.splunk.com/app/4707) — field extractions for Modbus, DNP3, IEC 61850
- [Splunk App for Industrial Asset Intelligence](https://splunkbase.splunk.com/app/5060) — asset-based correlation

## Files to create

```
overlays/splunk/
├── README.md                  (this file)
├── docker-compose.splunk.yml
└── inputs.conf                (Splunk file monitor config)
```
