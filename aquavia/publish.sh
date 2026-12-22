#!/usr/bin/env bash
# Build the Aquavia images for linux/amd64 and push them to GHCR, so students
# pull instead of build (./lab start pulls ghcr.io/cyberstepsde/ot-lab/<name>).
# SAFE BY DEFAULT: without --push it only prints what it would do.
#
#   ./publish.sh                 # dry run: show the commands
#   ./publish.sh --push          # build (native or emulated amd64) + push
#   SKIP_BUILD=1 ./publish.sh --push   # push already-built otlab/*:dev images
#
# Normally run by the "publish images" GitHub Actions workflow (native amd64,
# logs in with GITHUB_TOKEN). Locally: `docker login ghcr.io` first (a token
# with write:packages). Pushes :<IMAGE_TAG> (default 1.0) and :latest.
# New packages start PRIVATE: make each one public once in its GitHub package
# settings (Change visibility -> Public), or students' pulls fail.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OWNER="${GHCR_OWNER:-cyberstepsde}"
REPO="${GHCR_REPO:-ot-lab}"
TAG="${IMAGE_TAG:-1.0}"
REG="ghcr.io/${OWNER}/${REPO}"
PUSH=0; [ "${1:-}" = "--push" ] && PUSH=1
IMAGES=(plc plc2 devices historian ews firewall hmi attacker suricata zeek)

run(){ echo "+ $*"; if [ "$PUSH" = 1 ]; then "$@"; fi; }
# GHCR sometimes answers "denied" on the very first push of a NEW package
# (the package is still being created); a retry a few seconds later succeeds.
push(){ local n; for n in 1 2 3 4 5; do run docker push "$1" && return 0; [ "$PUSH" = 1 ] || return 0; echo "push failed, retry $n/5 in $((n*10))s" >&2; sleep $((n*10)); done; return 1; }

echo "Target: ${REG}/<image>:${TAG} and :latest  (linux/amd64)"
echo "Images: ${IMAGES[*]}"
echo

if [ "${SKIP_BUILD:-0}" != 1 ]; then
  # amd64 is what students run (Kali). On an amd64 host this is a native build.
  run env PLATFORM=linux/amd64 "$HERE/build-images.sh"
fi

for img in "${IMAGES[@]}"; do
  if [ "$PUSH" = 1 ]; then
    arch="$(docker image inspect -f '{{.Architecture}}' "otlab/${img}:dev")"
    [ "$arch" = amd64 ] || { echo "otlab/${img}:dev is $arch, not amd64 - refusing to push" >&2; exit 1; }
  fi
  for t in "$TAG" latest; do
    run docker tag "otlab/${img}:dev" "${REG}/${img}:${t}"
    push "${REG}/${img}:${t}"
  done
done

echo
if [ "$PUSH" = 0 ]; then
  echo "DRY RUN only. Re-run with --push to build and push."
else
  echo "Pushed. Check each package is Public: https://github.com/orgs/CyberstepsDE/packages?repo_name=${REPO}"
fi
