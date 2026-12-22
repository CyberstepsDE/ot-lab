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
# IT + DMZ bridges, PLC web traffic only (BPF "tcp port 8080"): a program
# upload routed in through the firewall shows its REAL source there (on the
# field it is NATed to 10.10.1.2). Modbus is not taken from these legs, so
# the Modbus alerts are not doubled.
WEB_NETS="${IDS_WEB_NETS:-10.10.4.1 10.10.35.1}"
LOG=/var/log/suricata
mkdir -p "$LOG"

_bridge(){ # gateway-ip -> bridge name (waits up to 60 s)
  local gw="$1" dev="" _
  for _ in $(seq 1 60); do
    dev=$(ip -o -4 addr show | awk -v gw="$gw" '$4 ~ "^"gw"/" {print $2; exit}')
    [ -n "$dev" ] && break
    sleep 1
  done
  echo "$dev"
}

ifaces=(); bpfs=()
for gw in $NETS; do
  dev=$(_bridge "$gw")
  if [ -n "$dev" ]; then echo "[ids] $gw -> sniffing bridge $dev"; ifaces+=("$dev"); bpfs+=("");
  else echo "[ids] WARNING: no bridge with $gw found (is the lab up?)"; fi
done
[ ${#ifaces[@]} -eq 0 ] && { echo "[ids] no interfaces to sniff, exiting"; exit 1; }
for gw in $WEB_NETS; do
  dev=$(_bridge "$gw")
  if [ -n "$dev" ]; then echo "[ids] $gw -> sniffing bridge $dev (PLC web only: tcp port 8080)"; ifaces+=("$dev"); bpfs+=("tcp port 8080");
  else echo "[ids] note: no bridge with $gw found, skipping"; fi
done

# build the af-packet section (one entry per bridge) into the config
afp=""; cid=90
for n in "${!ifaces[@]}"; do
  afp+="  - interface: ${ifaces[$n]}
    threads: 1
    cluster-id: $cid
    cluster-type: cluster_flow
    defrag: yes
    use-mmap: yes
    ring-size: 2048
    checksum-checks: no
"
  [ -n "${bpfs[$n]}" ] && afp+="    bpf-filter: \"${bpfs[$n]}\"
"
  cid=$((cid + 1))
done
sed "/@AF_PACKET@/{
r /dev/stdin
d
}" /etc/otlab/suricata.yaml.tmpl <<<"$afp" > /etc/otlab/suricata.yaml

: > "$LOG/fast.log"
echo "[ids] rules: $(grep -c '^alert' /etc/otlab/rules/aquavia.rules) in aquavia.rules, $( (grep -c '^alert' /etc/otlab/student/local.rules 2>/dev/null) || true) in your local.rules (aquavia/student-rules/)"
suricata -c /etc/otlab/suricata.yaml --af-packet --runmode workers -l "$LOG" &
spid=$!
# mirror alerts to stdout, so `./lab logs suricata` shows them live
tail -n0 -F "$LOG/fast.log" &
wait "$spid"
