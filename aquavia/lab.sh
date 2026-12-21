#!/usr/bin/env bash
# ============================================================
# Stadtwerke Aquavia OT lab - one command to run the plant.
#   lab start | stop | reset | status | logs [svc]
#   lab scenario <name>        switch the plant into a demo/exercise state
#   lab attack <script> [args] run an attacker script
#   lab alerts [N|-f|json|clear] read the Suricata IDS sensor's alerts
#   lab selftest               bring it up, check every scenario, report
# ============================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE="docker compose -f $HERE/docker-compose.yml"
COMPOSE_ALL="$COMPOSE --profile ids"   # includes the optional IDS sensor
cd "$HERE"

# ---- which images ----------------------------------------
# Default: prebuilt linux/amd64 images from GHCR (public, no login needed),
# pulled on the first ./lab start. `./lab build` builds everything from source
# instead and switches the lab to the local otlab/*:dev images (stored in
# aquavia/.env, which docker compose reads too). `./lab images ghcr` goes back.
GHCR_PREFIX="ghcr.io/cyberstepsde/ot-lab/"; GHCR_TAG="1.0"
LOCAL_PREFIX="otlab/"; LOCAL_TAG="dev"
IMAGES=(plc plc2 devices historian ews firewall hmi attacker suricata)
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

cmd_stop(){ $COMPOSE_ALL stop; c_green "Stopped (data kept, use 'reset' to wipe)."; }

cmd_reset(){
  _ensure_images
  c_dim "Resetting the plant to a clean default state..."
  FW_RULESET=permissive $COMPOSE_ALL down -v --remove-orphans
  FW_RULESET=permissive $COMPOSE up -d
  c_green "Reset done (default program, permissive firewall)."
}

cmd_logs(){ $COMPOSE_ALL logs -f "${1:-}"; }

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
    default)             _env_clear_versions; _plc_program aquavia_pump.st; FW_RULESET=permissive $COMPOSE up -d firewall; $COMPOSE up -d --force-recreate meter plc2 s7 camera >/dev/null 2>&1; docker compose -f "$HERE/docker-compose.yml" up -d --force-recreate attacker >/dev/null 2>&1; _ids_off; ;;
    ot3-hardened|ot8-blue) _plc_program aquavia_pump_hardened.st; FW_RULESET=segmented $COMPOSE up -d firewall; c_green "interlock + segmented firewall active"; _ids_on; ;;
    stuxnet|ot4)         _plc_program aquavia_pump_stuxnet.st; c_green "tampered program: HMI shows normal, motor overheats"; ;;
    ot3-insider)         docker compose -f "$HERE/docker-compose.yml" -f "$HERE/docker-compose.insider.yml" up -d attacker >/dev/null 2>&1; c_green "attacker now ON the field network (10.10.1.100, NIC eth1) for MITM"; c_dim "  run: ./lab attack 05_mitm.py --mode tamper --speed 9999   (auto-detects the field NIC; override with --iface)"; ;;
    ot2-old-firmware)    _env_clear_versions; FW_RULESET=permissive $COMPOSE up -d --force-recreate firewall meter plc2 s7 camera >/dev/null 2>&1; c_green "old-firmware state: meter 2.1, plc2 1.4.2, s7 V4.2.3, camera 10.12.114 (run ./lab patch <dev> to update)"; ;;
    ot2-patched)         cmd_patch all; ;;
    ot7-monitor)         _ids_on; c_dim "  alerts: ./lab alerts [-f|json]   live: ./lab logs suricata   (plant itself unchanged)"; ;;
    ot6-integrator-update) _plc_program aquavia_pump_stuxnet.st; c_green "an 'integrator update' with a hidden change is loaded (review it in OT 6)"; ;;
    "")   echo "scenarios: default ot2-old-firmware ot2-patched ot3-insider ot3-hardened ot6-integrator-update ot7-monitor ot8-blue stuxnet"; ;;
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
  patch) shift; cmd_patch "$@" ;;
  capture) shift; cmd_capture "$@" ;;
  attack) shift; cmd_attack "$@" ;;
  alerts) shift; cmd_alerts "$@" ;;
  selftest) cmd_selftest ;;
  build) cmd_build ;;
  images) shift; cmd_images "$@" ;;
  update) cmd_update ;;
  *) echo "usage: lab {start|stop|reset|status|build|images [ghcr|local]|update|logs [svc]|scenario <name>|patch <device>|capture <net> [secs]|attack <script> [args]|alerts [N|-f|json|clear]|selftest}"; exit 1 ;;
esac
