# Aquavia IDS sensor: Suricata 7 on Alpine, one small OT ruleset.
# Runs in the Docker HOST network namespace (network_mode: host) and sniffs the
# field + control Linux bridges, so it sees traffic BETWEEN containers
# (HMI -> PLC Modbus, attacker -> PLC), not only its own. See entrypoint.sh.
FROM alpine:3.21
RUN apk add --no-cache suricata iproute2 jq bash
COPY suricata.yaml.tmpl /etc/otlab/suricata.yaml.tmpl
COPY rules/ /etc/otlab/rules/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh && mkdir -p /var/log/suricata
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
