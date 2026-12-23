#!/bin/bash
# Aquavia Zeek sensor. Same trick as the Suricata sensor: run in the Docker
# host's network namespace and sniff the Linux bridge of the FIELD network
# (found by its gateway IP 10.10.1.1), which sees every frame between the
# HMI, the PLCs, the insider attacker and the firewall (10.10.1.2).
# Logs (JSON, one object per line) in /var/log/zeek:
#   conn.log            every connection: who talked to whom, how much
#   modbus.log          every Modbus request/response: function code, unit
#   aquavia_modbus.log  our script: function, register address, quantity,
#                       written values (aquavia.zeek)
#   http.log            web requests (OpenPLC web on :8080 - program uploads)
#   notice.log          anything our script flags
set -euo pipefail
NETS="${ZEEK_NETS:-10.10.1.1}"
cd /var/log/zeek
ifs=()
for gw in $NETS; do
  dev=""
  for _ in $(seq 1 60); do
    dev=$(ip -o -4 addr show | awk -v gw="$gw" '$4 ~ "^"gw"/" {print $2; exit}')
    [ -n "$dev" ] && break
    sleep 1
  done
  if [ -n "$dev" ]; then echo "[zeek] $gw -> sniffing bridge $dev"; ifs+=(-i "$dev");
  else echo "[zeek] WARNING: no bridge with $gw found (is the lab up?)"; fi
done
[ ${#ifs[@]} -eq 0 ] && { echo "[zeek] no interfaces to sniff, exiting"; exit 1; }
# -C: ignore checksums (bridged veth traffic has offloaded checksums)
echo "[zeek] started, logs in /var/log/zeek (./lab zeek)"
exec zeek -b -C "${ifs[@]}" /etc/otlab/aquavia.zeek
