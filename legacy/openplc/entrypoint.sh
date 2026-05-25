#!/bin/bash
# OT Lab — OpenPLC entrypoint
# Starts OpenPLC, then auto-uploads and starts the pump station program.
# If auto-load fails, the PLC still runs — upload manually at :8080

set -e
cd /workdir

echo "============================================="
echo " OT Lab — OpenPLC Runtime"
echo "============================================="

# ── Find and start the OpenPLC background process ─────────────
START_SCRIPT=""
for s in start_openplc.sh openplc.sh start.sh run.sh; do
    if [ -f "/workdir/$s" ]; then
        START_SCRIPT="/workdir/$s"
        break
    fi
done

if [ -z "$START_SCRIPT" ]; then
    echo "[!] No start script found in /workdir. Contents:"
    ls /workdir/
    exit 1
fi

echo "[*] Starting OpenPLC with: $START_SCRIPT"
"$START_SCRIPT" &
OPENPLC_PID=$!

# ── Wait for web UI to become available ───────────────────────
echo "[*] Waiting for OpenPLC web UI (up to 90s)..."
for i in $(seq 1 45); do
    if curl -sf "http://localhost:8080/" > /dev/null 2>&1; then
        echo "[+] OpenPLC web UI ready after ${i} attempts"
        break
    fi
    if [ "$i" -eq 45 ]; then
        echo "[!] Web UI did not start in time. PLC may still work."
        echo "    Access manually at http://localhost:8080"
        wait $OPENPLC_PID
        exit 0
    fi
    sleep 2
done

sleep 3

# ── Auto-load the pump station program ────────────────────────
# OpenPLC API flow (Python 2 Flask, ~2019 build):
#   1. POST /login               — get session cookie
#   2. POST /upload-program-action — registers file in openplc.db (needed before compile)
#   3. GET  /compile-program?file=<filename> — compiles
#   4. wait for compile
#   5. GET  /start_plc           — NOTE: underscore, not hyphen
COOKIE_JAR=$(mktemp)

echo "[*] Logging in (openplc/openplc)..."
curl -s -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
    --data "username=openplc&password=openplc" \
    --location \
    "http://localhost:8080/login" > /dev/null 2>&1
echo "    Logged in."

echo "[*] Registering pump_station.st in database..."
# The webserver runs from /workdir/webserver/ and expects files in ./st_files/
# (pump_station.st is copied there by the Dockerfile)
EPOCH=$(date +%s)
curl -s -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
    --data "prog_name=PumpStation&prog_descr=OT+Lab+Pump+Station+PLC&prog_file=pump_station.st&epoch_time=${EPOCH}" \
    "http://localhost:8080/upload-program-action" > /dev/null 2>&1
echo "    Registered."

echo "[*] Compiling pump_station.st..."
curl -s -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
    "http://localhost:8080/compile-program?file=pump_station.st" > /dev/null 2>&1
echo "    Compile initiated. Waiting 15s for build..."
sleep 15

echo "[*] Starting PLC execution..."
# Note: endpoint is /start_plc (underscore), not /start-plc (hyphen)
START_RESULT=$(curl -s -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
    "http://localhost:8080/start_plc" 2>&1)
echo "    Start response: $(echo "$START_RESULT" | head -3)"

rm -f "$COOKIE_JAR"

echo ""
echo "============================================="
echo " OpenPLC running"
echo " Web IDE:     http://localhost:8080"
echo " Credentials: openplc / openplc"
echo " Modbus TCP:  port 502 (host: 5020)"
echo ""
echo " Register map (Holding Registers):"
echo "   HR0  tank_level   (0-1000 = 0-100%)"
echo "   HR2  pump_1_cmd   (0/1)"
echo "   HR3  pump_2_cmd   (0/1)"
echo "   HR8  emergency_stop (write 1 to stop)"
echo "   HR6  setpoint_high (default 800)"
echo "   HR7  setpoint_low  (default 200)"
echo "============================================="

wait $OPENPLC_PID
