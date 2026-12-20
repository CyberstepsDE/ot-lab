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

WORKDIR /app
