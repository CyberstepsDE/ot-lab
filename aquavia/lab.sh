#!/usr/bin/env bash
# ============================================================
# Stadtwerke Aquavia OT lab - one command to run the plant.
#   lab start | stop | reset | status | logs [svc]
#   lab scenario <name>        switch the plant into a demo/exercise state
#   lab attack <script> [args] run an attacker script
#   lab selftest               bring it up, check every scenario, report
# ============================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE="docker compose -f $HERE/docker-compose.yml"
cd "$HERE"

# field IPs
PLC1=10.10.1.10; PLC2=10.10.1.11; S7=10.10.1.20; METER=10.10.1.21
OPCUA=10.10.1.22; CAM=10.10.1.23; UPS=10.10.1.24; HMI_FIELD=10.10.1.5

c_green(){ printf '\033[32m%s\033[0m\n' "$*"; }
c_red(){   printf '\033[31m%s\033[0m\n' "$*"; }
c_dim(){   printf '\033[2m%s\033[0m\n' "$*"; }

_in_plc(){ docker exec aquavia-plc1 "$@"; }

# read/write PLC1 from inside its own container (localhost:502) - independent
# of the firewall, so interlock tests work even when segmentation blocks the
# attacker. kind: ir/hr ; for write pass a 4th arg (value).
_plc_local(){ # kind addr [value]
  docker exec -i aquavia-plc1 /workdir/.venv/bin/python3 - "$1" "$2" "${3:-}" <<'PY' 2>/dev/null || echo ERR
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
  docker exec -i aquavia-attacker python3 - "$1" "$2" "$3" <<'PY' 2>/dev/null || echo ERR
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

cmd_start(){
  c_dim "Starting Aquavia (ruleset: ${FW_RULESET:-permissive})..."
  $COMPOSE up -d
  c_green "Up. FUXA http://localhost:1881  |  OpenPLC http://localhost:8080 (openplc/openplc)  |  Historian http://localhost:8086"
  c_dim "Attacker shell: docker exec -it aquavia-attacker bash    (or ./lab attack 01_recon.py)"
}

cmd_stop(){ $COMPOSE stop; c_green "Stopped (data kept, use 'reset' to wipe)."; }

cmd_reset(){
  c_dim "Resetting the plant to a clean default state..."
  FW_RULESET=permissive $COMPOSE down -v --remove-orphans
  FW_RULESET=permissive $COMPOSE up -d
  c_green "Reset done (default program, permissive firewall)."
}

cmd_logs(){ $COMPOSE logs -f "${1:-}"; }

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

cmd_scenario(){
  local name="${1:-}"
  case "$name" in
    default)             _plc_program aquavia_pump.st; FW_RULESET=permissive $COMPOSE up -d firewall; docker compose -f "$HERE/docker-compose.yml" up -d --force-recreate attacker >/dev/null 2>&1; ;;
    ot3-hardened|ot8-blue) _plc_program aquavia_pump_hardened.st; FW_RULESET=segmented $COMPOSE up -d firewall; c_green "interlock + segmented firewall active"; ;;
    stuxnet|ot4)         _plc_program aquavia_pump_stuxnet.st; c_green "tampered program: HMI shows normal, motor overheats"; ;;
    ot3-insider)         docker compose -f "$HERE/docker-compose.yml" -f "$HERE/docker-compose.insider.yml" up -d attacker >/dev/null 2>&1; c_green "attacker now ON the field network (10.10.1.100, iface eth0) for MITM"; c_dim "  run: ./lab attack 05_mitm.py --iface eth0 --mode tamper --speed 9999"; ;;
    ot2-old-firmware)    FW_RULESET=permissive $COMPOSE up -d firewall; c_green "old-firmware inventory state (devices advertise old versions)"; ;;
    ot7-monitor)         c_dim "monitoring overlay (Suricata/Zeek) is documented in overlays/ - see README"; ;;
    ot6-integrator-update) _plc_program aquavia_pump_stuxnet.st; c_green "an 'integrator update' with a hidden change is loaded (review it in OT 6)"; ;;
    "")   echo "scenarios: default ot2-old-firmware ot3-insider ot3-hardened ot6-integrator-update ot7-monitor ot8-blue stuxnet"; ;;
    *)    c_red "unknown scenario: $name"; exit 1; ;;
  esac
}

cmd_attack(){
  local script="${1:-}"; shift || true
  [ -z "$script" ] && { echo "scripts:"; docker exec aquavia-attacker ls /attacker/scripts; return; }
  docker exec -it aquavia-attacker python3 "/attacker/scripts/$script" "$@"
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

  echo "-- restoring default --"; cmd_scenario default >/dev/null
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
  attack) shift; cmd_attack "$@" ;;
  selftest) cmd_selftest ;;
  *) echo "usage: lab {start|stop|reset|status|logs [svc]|scenario <name>|attack <script> [args]|selftest}"; exit 1 ;;
esac
