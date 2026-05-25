#!/bin/sh
ip route add 192.168.2.0/24 via 192.168.3.2 2>/dev/null || true
ip route add 192.168.5.0/24 via 192.168.3.2 2>/dev/null || true
sleep 5
exec "$@"
