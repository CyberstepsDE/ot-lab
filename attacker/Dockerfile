FROM python:3.11-slim

# System tools for network attacks and traffic capture
RUN apt-get update && apt-get install -y --no-install-recommends \
    tcpdump \
    nmap \
    netcat-openbsd \
    iputils-ping \
    iproute2 \
    iptables \
    net-tools \
    curl \
    wget \
    dsniff \
    arping \
    procps \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /attacks

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY scripts/ /attacks/scripts/
RUN chmod +x /attacks/scripts/*.py 2>/dev/null || true

CMD ["/bin/bash", "-c", "cat /attacks/scripts/BANNER && exec bash"]
