#!/usr/bin/env bash
# Build every Aquavia image locally (from source). Run once on a fresh machine;
# ./lab start then uses the local images. Order matters: bases first.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FUXA_TAG="${FUXA_TAG:-v1.3.6}"
PLATFORM="${PLATFORM:-}"            # e.g. PLATFORM=linux/amd64 to cross-build
P=(); [ -n "$PLATFORM" ] && P=(--platform "$PLATFORM")

echo "[1/9] pydev base";    docker build "${P[@]}" -t otlab/pydev:dev -f "$HERE/images/pydev.Dockerfile" "$HERE/images"
echo "[2/9] FUXA base (cloning $FUXA_TAG)"
tmp="$(mktemp -d)"; git clone --depth 1 --branch "$FUXA_TAG" https://github.com/frangoteam/FUXA "$tmp/fuxa"
docker build "${P[@]}" -t otlab/hmi:base "$tmp/fuxa"; rm -rf "$tmp"
echo "[3/9] plc (OpenPLC from source)"; docker build "${P[@]}" -t otlab/plc:dev       "$HERE/images/plc"
echo "[4/9] plc2";       docker build "${P[@]}" -t otlab/plc2:dev      "$HERE/images/plc2"
echo "[5/9] devices";    docker build "${P[@]}" -t otlab/devices:dev   "$HERE/images/devices"
echo "[6/9] historian";  docker build "${P[@]}" -t otlab/historian:dev "$HERE/images/historian"
echo "[7/9] ews";        docker build "${P[@]}" -t otlab/ews:dev       "$HERE/images/ews"
echo "[8/9] firewall";   docker build "${P[@]}" -t otlab/firewall:dev  "$HERE/images/firewall"
echo "[9/9] hmi + attacker"
docker build "${P[@]}" -t otlab/hmi:dev "$HERE/images/hmi"
docker build "${P[@]}" -t otlab/attacker:dev "$HERE/attacker"
echo "Done. All otlab/*:dev images built."
