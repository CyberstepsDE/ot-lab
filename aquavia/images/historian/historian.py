#!/usr/bin/env python3
"""
Stadtwerke Aquavia - process historian (DMZ, light).

Polls the field PLCs over Modbus every few seconds and stores a rolling
time series in SQLite, then serves a small web page + JSON API so the
control room can see "what happened at night" (OT 10). Read-only to the
plant; it only reads registers.

Web:  http://<host>:8086/           dashboard (recent values)
API:  http://<host>:8086/api/series?tag=pump1_speed&mins=60
"""
import os, time, threading, sqlite3, json, logging
from flask import Flask, request, Response
from pymodbus.client import ModbusTcpClient

logging.basicConfig(level=logging.INFO, format="%(asctime)s historian %(message)s")
log = logging.getLogger("hist")

PLC1 = os.getenv("PLC1_IP", "10.10.1.10")
PLC2 = os.getenv("PLC2_IP", "10.10.1.11")
PORT = int(os.getenv("HIST_PORT", "8086"))
DB = os.getenv("HIST_DB", "/data/historian.db")
PERIOD = int(os.getenv("HIST_PERIOD", "5"))

os.makedirs(os.path.dirname(DB), exist_ok=True)

# tag -> (plc, kind, address)   kind: ir/hr/co/di
TAGS = {
    "pump1_running":   (PLC1, "co", 0),
    "pump1_speed":     (PLC1, "ir", 10),
    "discharge_pressure": (PLC1, "ir", 2),
    "flow":            (PLC1, "ir", 3),
    "pump1_motor_temp":(PLC1, "ir", 11),
    "reservoir_level": (PLC2, "ir", 0),
    "chlorine":        (PLC2, "ir", 1),
    "turbidity":       (PLC2, "ir", 5),
}


def db():
    c = sqlite3.connect(DB)
    c.execute("CREATE TABLE IF NOT EXISTS samples(ts INTEGER, tag TEXT, val REAL)")
    return c


def poll_loop():
    conn = db()
    while True:
        rows = []
        now = int(time.time())
        for name, (ip, kind, addr) in TAGS.items():
            try:
                cl = ModbusTcpClient(ip, port=502, timeout=2)
                if not cl.connect():
                    continue
                if kind == "ir":
                    r = cl.read_input_registers(addr, count=1, slave=1); v = r.registers[0]
                elif kind == "hr":
                    r = cl.read_holding_registers(addr, count=1, slave=1); v = r.registers[0]
                elif kind == "co":
                    r = cl.read_coils(addr, count=1, slave=1); v = 1 if r.bits[0] else 0
                else:
                    r = cl.read_discrete_inputs(addr, count=1, slave=1); v = 1 if r.bits[0] else 0
                cl.close()
                rows.append((now, name, float(v)))
            except Exception:
                continue
        if rows:
            conn.executemany("INSERT INTO samples VALUES(?,?,?)", rows)
            # keep ~24h
            conn.execute("DELETE FROM samples WHERE ts < ?", (now - 86400,))
            conn.commit()
        time.sleep(PERIOD)


app = Flask(__name__)


@app.route("/api/series")
def series():
    tag = request.args.get("tag", "pump1_speed")
    mins = int(request.args.get("mins", "60"))
    conn = db()
    cur = conn.execute("SELECT ts,val FROM samples WHERE tag=? AND ts>? ORDER BY ts",
                       (tag, int(time.time()) - mins * 60))
    data = [{"ts": r[0], "val": r[1]} for r in cur.fetchall()]
    return Response(json.dumps(data), mimetype="application/json")


@app.route("/")
def index():
    conn = db()
    latest = {}
    for name in TAGS:
        r = conn.execute("SELECT ts,val FROM samples WHERE tag=? ORDER BY ts DESC LIMIT 1",
                        (name,)).fetchone()
        latest[name] = r[1] if r else None
    rows = "".join(f"<tr><td>{k}</td><td>{'-' if v is None else v}</td></tr>" for k, v in latest.items())
    html = f"""<!doctype html><html><head><title>Aquavia Historian</title>
<meta http-equiv="refresh" content="5">
<style>body{{font-family:sans-serif;background:#0b1b2b;color:#dfe}}table{{border-collapse:collapse}}
td{{border:1px solid #2a6de5;padding:6px 14px}}</style></head>
<body><h2>Stadtwerke Aquavia - Process Historian</h2>
<p>Latest sampled values (every {PERIOD}s). API: <code>/api/series?tag=pump1_speed&amp;mins=60</code></p>
<table>{rows}</table></body></html>"""
    return Response(html, mimetype="text/html")


if __name__ == "__main__":
    threading.Thread(target=poll_loop, daemon=True).start()
    log.info("historian polling %s,%s -> :%d", PLC1, PLC2, PORT)
    app.run(host="0.0.0.0", port=PORT)
