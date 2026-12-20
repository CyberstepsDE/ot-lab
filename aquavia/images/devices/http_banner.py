#!/usr/bin/env python3
"""
HTTP banner device - information-only (OT 2 inventory).

A tiny HTTP service that pretends to be an embedded OT appliance's web
login (a network camera, a UPS, a managed switch...). It sets a Server
header and a login page that name the vendor / model / firmware, so
students fingerprint it over HTTP and look up its CVEs. No real login,
no control. Everything comes from env so one image serves many devices.

Env: DEV_VENDOR, DEV_MODEL, DEV_FW, DEV_SERVER (Server header),
     DEV_KIND (camera|ups|switch), HTTP_PORT (default 80).
"""
import os
from flask import Flask, Response

VENDOR = os.getenv("DEV_VENDOR", "AXIS")
MODEL  = os.getenv("DEV_MODEL", "P1375 Network Camera")
FW     = os.getenv("DEV_FW", "10.12.114")
SERVER = os.getenv("DEV_SERVER", "Boa/0.94.14rc21")
KIND   = os.getenv("DEV_KIND", "camera")
PORT   = int(os.getenv("HTTP_PORT", "80"))

app = Flask(__name__)

# Werkzeug's dev server sends its own "Server: Werkzeug/x Python/y" header
# first, which gives the emulation away. Make it send the device's banner.
from werkzeug.serving import WSGIRequestHandler
WSGIRequestHandler.version_string = lambda self: SERVER


@app.route("/")
def index():
    html = f"""<!doctype html><html><head>
<title>{VENDOR} {MODEL}</title></head>
<body style="font-family:sans-serif">
<h2>{VENDOR} {MODEL}</h2>
<p>Firmware version: <b>{FW}</b></p>
<p>Device type: {KIND}</p>
<form method="post" action="/login">
  User: <input name="u"><br>Password: <input name="p" type="password"><br>
  <button>Sign in</button>
</form>
<hr><small>&copy; {VENDOR}. Aquavia field network device.</small>
</body></html>"""
    return Response(html, mimetype="text/html")


@app.route("/login", methods=["POST"])
def login():
    return Response("Authentication failed.", status=401, mimetype="text/plain")


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=PORT)
