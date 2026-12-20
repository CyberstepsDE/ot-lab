#!/bin/bash
# Aquavia firewall/router. Enables forwarding and applies a rule set.
# RULESET env picks the file in /etc/otlab/rules (default: permissive).
set -e
RULESET="${RULESET:-permissive}"
echo "[firewall] enabling IPv4 forwarding"
sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || echo "1" > /proc/sys/net/ipv4/ip_forward || true

RULES="/etc/otlab/rules/${RULESET}.rules"
if [ ! -f "$RULES" ]; then
    echo "[firewall] ruleset '$RULESET' not found, falling back to permissive"
    RULES="/etc/otlab/rules/permissive.rules"
fi
echo "[firewall] applying ruleset: $RULESET"
# shellcheck disable=SC1090
. "$RULES"

echo "[firewall] active FORWARD policy:"
iptables -S FORWARD | sed 's/^/[firewall]   /'
echo "[firewall] up. routing IT(10.10.4) DMZ(10.10.35) Control(10.10.2) Field(10.10.1)"
# keep alive, re-print nothing
exec tail -f /dev/null
