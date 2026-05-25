FROM python:3.11-slim

RUN apt-get update -q && \
    apt-get install -y -q \
        nmap netcat-openbsd tcpdump \
        net-tools iproute2 arp-scan \
        curl wget iputils-ping \
        libpcap-dev gcc \
    && rm -rf /var/lib/apt/lists/*

RUN pip3 install --no-cache-dir \
    pymodbus==3.6.9 \
    scapy \
    colorama

WORKDIR /attacker
COPY scripts/ /attacker/scripts/

CMD ["/bin/bash"]
