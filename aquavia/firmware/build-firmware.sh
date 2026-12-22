#!/usr/bin/env bash
# ============================================================
# Build the Aquavia lab firmware images (OT 6 - analysing an
# unknown firmware with AI). Entirely our own, fictional:
#   AQ-FD200 "field device", AquaOS 2.4 - a tiny squashfs rootfs.
# Produces two images under firmware/images/:
#   aq-fd200-2.4.1.squashfs       clean, as shipped
#   aq-fd200-2.4.2-update.squashfs  a maintenance "update" with a
#                                   small HIDDEN change to find by diff
# NOT vendor firmware. Needs mksquashfs (squashfs-tools); if it is
# not on the host, this runs it inside a throwaway Debian container.
# ============================================================
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
OUT="$HERE/images"; mkdir -p "$OUT"

build(){ # mksquashfs available here - do the real work
  rm -rf /tmp/fw-clean /tmp/fw-mod; cp -r "$HERE/rootfs" /tmp/fw-clean
  # ---- the tampered update: start from the clean tree, apply a small change ----
  cp -r "$HERE/rootfs" /tmp/fw-mod
  # 1) version bump (the honest part of the "update")
  sed -i 's/^firmware: 2.4.1/firmware: 2.4.2/; s/^built:    2025-01-18/built:    2026-12-10/' /tmp/fw-mod/etc/version
  sed -i 's/VERSION="2.4.1"/VERSION="2.4.2"/; s/aquaos-2.4.1-20250118/aquaos-2.4.2-20261210/' /tmp/fw-mod/etc/os-release
  # 2) THE TAMPER: a backdoor. telnet flipped on, a root telnet shell on an odd
  #    port added to start-up, and the mgmt ACL widened to any host.
  sed -i 's/^telnet_enabled=0/telnet_enabled=1/' /tmp/fw-mod/etc/config/device.conf
  sed -i 's#^mgmt_allow_cidr=10.10.2.0/24#mgmt_allow_cidr=0.0.0.0/0#' /tmp/fw-mod/etc/config/device.conf
  sed -i 's|^echo "AquaOS up"|/usr/sbin/telnetd -l /bin/sh -p 2323 \&   # svc maintenance shell\necho "AquaOS up"|' /tmp/fw-mod/etc/init.d/rcS
  # 3) an added file: an attacker SSH key dropped in
  mkdir -p /tmp/fw-mod/root/.ssh
  echo 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILABONLYfakeKEYnotArealSecret000000000000000 svc@nordwasser' > /tmp/fw-mod/root/.ssh/authorized_keys
  for t in clean mod; do find /tmp/fw-$t -exec touch -d 2025-01-18T00:00:00 {} +; done
  touch -d 2026-12-10T00:00:00 /tmp/fw-mod/etc/version /tmp/fw-mod/etc/os-release /tmp/fw-mod/etc/config/device.conf /tmp/fw-mod/etc/init.d/rcS /tmp/fw-mod/root/.ssh/authorized_keys
  rm -f "$OUT/aq-fd200-2.4.1.squashfs" "$OUT/aq-fd200-2.4.2-update.squashfs"
  mksquashfs /tmp/fw-clean "$OUT/aq-fd200-2.4.1.squashfs"        -noappend -all-root -quiet -mkfs-time 1737158400 -all-time 1737158400
  mksquashfs /tmp/fw-mod   "$OUT/aq-fd200-2.4.2-update.squashfs" -noappend -all-root -quiet -mkfs-time 1737158400 -all-time 1737158400
  echo "built:"; ls -l "$OUT"/*.squashfs
}

# Always build inside a Debian container: deterministic GNU sed/touch + mksquashfs,
# so the images are byte-identical on macOS and Linux (host tooling varies).
if [ "${FW_IN_CONTAINER:-}" = 1 ]; then
  build
else
  echo "building firmware inside a Debian container (squashfs-tools)..."
  docker run --rm -e FW_IN_CONTAINER=1 -v "$HERE":/fw -w /fw debian:trixie-slim sh -c \
    "apt-get update -qq >/dev/null && apt-get install -y -qq squashfs-tools >/dev/null && bash build-firmware.sh"
fi
