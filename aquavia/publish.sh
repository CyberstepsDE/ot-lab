#!/usr/bin/env bash
# Build Aquavia images for linux/amd64 and push to GHCR so students pull
# instead of build. SAFE BY DEFAULT: prints what it would do; only pushes with
# --push. Needs: a GitHub login (`gh auth login` or `docker login ghcr.io`),
# the repo CyberstepsDE/ot-lab to exist, and Roman's go.
#
#   ./publish.sh                 # dry run: show the commands
#   ./publish.sh --push          # actually build+push amd64 images (needs sign-off)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OWNER="${GHCR_OWNER:-cyberstepsde}"
REPO="${GHCR_REPO:-ot-lab}"
TAG="${IMAGE_TAG:-1.0}"
REG="ghcr.io/${OWNER}/${REPO}"
PUSH=0; [ "${1:-}" = "--push" ] && PUSH=1

IMAGES=(plc plc2 devices historian ews firewall hmi attacker suricata)
echo "Target registry: ${REG}/<image>:${TAG}  (linux/amd64)"
echo

run(){ echo "+ $*"; [ "$PUSH" = 1 ] && "$@"; }

if [ "$PUSH" = 1 ]; then
  echo "PUSHING (sign-off assumed). Ensure 'gh auth login' / 'docker login ghcr.io' done."
  run docker buildx create --use --name otlab 2>/dev/null || true
  # FUXA base is needed for the hmi build:
  tmp="$(mktemp -d)"; git clone --depth 1 --branch "${FUXA_TAG:-v1.3.6}" https://github.com/frangoteam/FUXA "$tmp/fuxa"
  run docker build --platform linux/amd64 -t otlab/hmi:base "$tmp/fuxa"
fi

for img in "${IMAGES[@]}"; do
  case "$img" in
    plc) ctx="$HERE/images/plc";;
    plc2) ctx="$HERE/images/plc2";;
    devices) ctx="$HERE/images/devices";;
    historian) ctx="$HERE/images/historian";;
    ews) ctx="$HERE/images/ews";;
    firewall) ctx="$HERE/images/firewall";;
    hmi) ctx="$HERE/images/hmi";;
    attacker) ctx="$HERE/attacker";;
    suricata) ctx="$HERE/images/suricata";;
  esac
  run docker buildx build --platform linux/amd64 -t "${REG}/${img}:${TAG}" "$ctx" --push
done

echo
echo "After pushing, point the compose at GHCR:"
echo "  IMAGE_PREFIX=${REG}/ IMAGE_TAG=${TAG} docker compose -f aquavia/docker-compose.yml up -d"
echo "(or edit the image: lines from otlab/<x>:dev to ${REG}/<x>:${TAG})"
[ "$PUSH" = 0 ] && echo && echo "DRY RUN only. Re-run with --push once Roman signs off and the repo exists."
