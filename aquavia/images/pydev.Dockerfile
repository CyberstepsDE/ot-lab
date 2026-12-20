# Shared base for Aquavia's Python devices (PLC2, info devices, historian, EWS).
# One small image, reused everywhere, so the whole plant stays light on RAM.
FROM python:3.12-slim

RUN pip install --no-cache-dir \
        "pymodbus==3.6.9" \
        "asyncua==1.1.5" \
        "flask==3.0.3" \
    && apt-get update \
    && apt-get install -y --no-install-recommends iproute2 iputils-ping curl \
    && rm -rf /var/lib/apt/lists/*

# Route cross-zone traffic through the Purdue firewall. FW_GW = firewall IP
# on this container's network. Skips directly-connected subnets.
RUN printf '%s\n' \
  '#!/bin/sh' \
  'GW="$FW_GW"; [ -z "$GW" ] && exit 0' \
  'for net in 10.10.1.0/24 10.10.2.0/24 10.10.4.0/24 10.10.35.0/24; do' \
  '  ip route show "$net" | grep -q "scope link" && continue' \
  '  ip route replace "$net" via "$GW" 2>/dev/null || true' \
  'done' > /usr/local/bin/otlab-route \
  && chmod +x /usr/local/bin/otlab-route

WORKDIR /app
