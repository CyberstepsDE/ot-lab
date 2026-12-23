# Aquavia network sensor #2: Zeek (OT 7). Writes conn.log + modbus.log and an
# Aquavia log with Modbus register addresses (aquavia.zeek), in JSON.
# Zeek from the Zeek project's own Debian packages (openSUSE Build Service,
# security:zeek), amd64 + arm64. Runs in the Docker HOST network namespace and
# sniffs the field bridge, like the Suricata sensor (see entrypoint.sh).
FROM debian:trixie-slim
RUN apt-get update -q && apt-get install -y -q --no-install-recommends \
        ca-certificates curl gnupg iproute2 jq \
    && curl -fsSL https://download.opensuse.org/repositories/security:zeek/Debian_13/Release.key \
       | gpg --dearmor > /usr/share/keyrings/zeek.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/zeek.gpg] https://download.opensuse.org/repositories/security:/zeek/Debian_13/ /" \
       > /etc/apt/sources.list.d/zeek.list \
    && apt-get update -q && apt-get install -y -q --no-install-recommends zeek-core \
    && apt-get purge -y gnupg && apt-get autoremove -y && rm -rf /var/lib/apt/lists/*
ENV PATH=/opt/zeek/bin:$PATH
COPY aquavia.zeek /etc/otlab/aquavia.zeek
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh && mkdir -p /var/log/zeek
WORKDIR /var/log/zeek
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
