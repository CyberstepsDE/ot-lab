# ============================================================
# Stadtwerke Aquavia - Purdue firewall / router.
# The ONLY L3 path between IT / DMZ / Control / Field. In the
# default plant it forwards almost everything (the plant was
# never segmented) - students write DROP rules in OT 3 and OT 8.
# ============================================================
FROM alpine:3.20

RUN apk add --no-cache iptables iproute2 bash

COPY rules/ /etc/otlab/rules/
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
