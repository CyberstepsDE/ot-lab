#!/bin/bash
# Aquavia Suricata sensor.
#
# HOW IT SEES THE PLANT TRAFFIC
# On a Docker bridge network each container only sees its own packets. The
# switch itself is a Linux bridge in the Docker host (br-xxxxxxxxxxxx), and a
# bridge put into promiscuous mode hands a copy of EVERY frame it forwards to
# anyone sniffing it. So this container runs with network_mode: host and
# AF_PACKET-sniffs the bridges of the networks we care about:
#   field   10.10.1.0/24  (HMI field NIC 10.10.1.5 -> PLCs, insider attacker,
#                          and anything the firewall routes in from IT/DMZ)
#   control 10.10.2.0/24  (HMI, EWS)
# The bridge names are random per install, so we find each one by the gateway
# IP Docker puts on it (10.10.1.1, 10.10.2.1).
set -euo pipefail
NETS="${IDS_NETS:-10.10.1.1 10.10.2.1}"
LOG=/var/log/suricata
mkdir -p "$LOG"

ifaces=()
for gw in $NETS; do
  dev=""
  for _ in $(seq 1 60); do
    dev=$(ip -o -4 addr show | awk -v gw="$gw" '$4 ~ "^"gw"/" {print $2; exit}')
    [ -n "$dev" ] && break
    sleep 1
  done
  if [ -n "$dev" ]; then echo "[ids] $gw -> sniffing bridge $dev"; ifaces+=("$dev");
  else echo "[ids] WARNING: no bridge with $gw found (is the lab up?)"; fi
done
[ ${#ifaces[@]} -eq 0 ] && { echo "[ids] no interfaces to sniff, exiting"; exit 1; }

# build the af-packet section (one entry per bridge) into the config
afp=""; cid=90
for i in "${ifaces[@]}"; do
  afp+="  - interface: $i
    threads: 1
    cluster-id: $cid
    cluster-type: cluster_flow
    defrag: yes
    use-mmap: yes
    ring-size: 2048
    checksum-checks: no
"
  cid=$((cid + 1))
done
sed "/@AF_PACKET@/{
r /dev/stdin
d
}" /etc/otlab/suricata.yaml.tmpl <<<"$afp" > /etc/otlab/suricata.yaml

: > "$LOG/fast.log"
echo "[ids] rules: $(grep -c '^alert' /etc/otlab/rules/aquavia.rules) loaded from aquavia.rules"
suricata -c /etc/otlab/suricata.yaml --af-packet --runmode workers -l "$LOG" &
spid=$!
# mirror alerts to stdout, so `./lab logs suricata` shows them live
tail -n0 -F "$LOG/fast.log" &
wait "$spid"
