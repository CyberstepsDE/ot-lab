# ELK Overlay — Elasticsearch + Kibana

This overlay adds an Elasticsearch + Kibana SIEM stack to any lab. It ingests Suricata `eve.json` alerts and optionally Modbus raw logs via Logstash/Filebeat.

## What it does

- Runs Elasticsearch 8.x (single-node, no TLS for lab use)
- Runs Kibana with pre-built OT Security dashboards
- Accepts Suricata EVE JSON via Filebeat
- Provides alert timeline, attack pattern visualisation, and geo-map of source IPs

## Stack versions

| Component     | Image                              | Port   |
|---------------|------------------------------------|--------|
| Elasticsearch | docker.elastic.co/elasticsearch/8.x | 9200  |
| Kibana        | docker.elastic.co/kibana/8.x        | 5601  |
| Filebeat      | docker.elastic.co/beats/filebeat/8.x | —    |

## Usage

```bash
# Start the lab first
cd labs/pump-station
docker compose up -d

# Start ELK alongside the lab
docker compose -f docker-compose.yml \
               -f ../../overlays/ids/docker-compose.ids.yml \
               -f ../../overlays/elk/docker-compose.elk.yml up -d

# Open Kibana
open http://localhost:5601

# Default credentials (lab-only, change for any non-lab use)
# Username: elastic   Password: changeme
```

## Compose snippet

```yaml
# overlays/elk/docker-compose.elk.yml
services:
  elasticsearch:
    image: docker.elastic.co/elasticsearch/elasticsearch:8.13.0
    container_name: elasticsearch
    environment:
      - discovery.type=single-node
      - xpack.security.enabled=false
      - ES_JAVA_OPTS=-Xms512m -Xmx512m
    ports:
      - "9200:9200"
    volumes:
      - esdata:/usr/share/elasticsearch/data

  kibana:
    image: docker.elastic.co/kibana/kibana:8.13.0
    container_name: kibana
    ports:
      - "5601:5601"
    environment:
      - ELASTICSEARCH_HOSTS=http://elasticsearch:9200
    depends_on:
      - elasticsearch

  filebeat:
    image: docker.elastic.co/beats/filebeat:8.13.0
    container_name: filebeat
    user: root
    volumes:
      - suricata-logs:/var/log/suricata:ro
      - ./filebeat.yml:/usr/share/filebeat/filebeat.yml:ro
    depends_on:
      - elasticsearch

volumes:
  esdata:
  suricata-logs:
    external: true
```

## Recommended Kibana dashboards

1. **OT Alert Timeline** — alert.signature over time, coloured by severity
2. **Top Talkers** — source IPs sending most traffic to port 502
3. **Modbus Function Code Distribution** — FC05/FC06/FC16 write vs FC03/FC04 read ratio
4. **Attack Scenario Correlation** — group alerts by kill-chain phase

## Files to create

```
overlays/elk/
├── README.md                  (this file)
├── docker-compose.elk.yml
└── filebeat.yml               (Filebeat config pointing at suricata logs)
```
