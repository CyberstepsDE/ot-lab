# ============================================================
# Stadtwerke Aquavia - Attacker workstation.
# Debian + OT/network tooling + our attack scripts. Starts on
# the IT network; scenarios also attach it to field/control.
# netfilterqueue is included for the reliable Modbus MITM.
# ============================================================
FROM python:3.11-slim

RUN apt-get update -q && apt-get install -y -q --no-install-recommends \
        nmap netcat-openbsd tcpdump net-tools iproute2 arp-scan iputils-ping \
        curl wget iptables libpcap-dev libnetfilter-queue-dev gcc \
        binwalk squashfs-tools cpio file xxd \
    && rm -rf /var/lib/apt/lists/*

RUN pip3 install --no-cache-dir \
        pymodbus==3.6.9 \
        scapy==2.5.0 \
        asyncua==1.1.5 \
        requests==2.31.0 \
        colorama==0.4.6 \
        netfilterqueue==1.1.0

WORKDIR /attacker
COPY scripts/ /attacker/scripts/
RUN chmod +x /attacker/scripts/*.py 2>/dev/null || true
CMD ["/bin/bash"]
