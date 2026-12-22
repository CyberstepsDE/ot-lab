#!/usr/bin/env bash
# Build every Aquavia image locally from source, tagged otlab/<name>:dev.
# Normally you don't need this: ./lab start pulls the prebuilt GHCR images.
# Use `./lab build` (runs this and switches the lab to the local images).
# publish.sh also uses it to produce the images it pushes. Bases first.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FUXA_TAG="${FUXA_TAG:-v1.3.6}"
PLATFORM="${PLATFORM:-}"            # e.g. PLATFORM=linux/amd64 to cross-build
P=(--label "org.opencontainers.image.source=https://github.com/CyberstepsDE/ot-lab")
[ -n "$PLATFORM" ] && P+=(--platform "$PLATFORM")

echo "[1/11] pydev base";    docker build "${P[@]}" -t otlab/pydev:dev -f "$HERE/images/pydev.Dockerfile" "$HERE/images"
echo "[2/11] FUXA base (cloning $FUXA_TAG)"
tmp="$(mktemp -d)"; git clone --depth 1 --branch "$FUXA_TAG" https://github.com/frangoteam/FUXA "$tmp/fuxa"
docker build "${P[@]}" -t otlab/hmi:base "$tmp/fuxa"; rm -rf "$tmp"
echo "[3/11] plc (OpenPLC from source)"; docker build "${P[@]}" -t otlab/plc:dev       "$HERE/images/plc"
echo "[4/11] plc2";       docker build "${P[@]}" -t otlab/plc2:dev      "$HERE/images/plc2"
echo "[5/11] devices";    docker build "${P[@]}" -t otlab/devices:dev   "$HERE/images/devices"
echo "[6/11] historian";  docker build "${P[@]}" -t otlab/historian:dev "$HERE/images/historian"
echo "[7/11] ews";        docker build "${P[@]}" -t otlab/ews:dev       "$HERE/images/ews"
echo "[8/11] firewall";   docker build "${P[@]}" -t otlab/firewall:dev  "$HERE/images/firewall"
echo "[9/11] hmi + attacker"
docker build "${P[@]}" -t otlab/hmi:dev "$HERE/images/hmi"
docker build "${P[@]}" -t otlab/attacker:dev "$HERE/attacker"
echo "[10/11] suricata (IDS sensor)"; docker build "${P[@]}" -t otlab/suricata:dev "$HERE/images/suricata"
echo "[11/11] zeek (network sensor, OT 7)"; docker build "${P[@]}" -t otlab/zeek:dev "$HERE/images/zeek"
echo "Done. All otlab/*:dev images built."
