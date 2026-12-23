#!/usr/bin/env bash
# ============================================================
# Exercise OT 6 - "Catch it": PLC program integrity check.
#
# A field technician's job: prove the PLC is running the approved
# program and nothing else. This script is the starter - it has
# GAPS marked TODO. Fill them in, then run it against the lab:
#
#   # approved plant - should say OK:
#   ./lab scenario ot6-approved
#   exercises/ot6/ex-ot6-integrity-check/check_program.sh
#
#   # integrator update loaded - should say CHANGED and show the diff:
#   ./lab scenario ot6-integrator-update 3m
#   exercises/ot6/ex-ot6-integrity-check/check_program.sh
#
# What a real integrity check does, and you build here:
#   1. export the program the PLC is ACTUALLY running
#   2. hash it (sha256) and compare with the approved hash
#   3. if they differ, show WHAT changed (a diff) so an engineer can judge it
#
# The lab already gives you the pieces - you wire them together:
#   ./lab program export [file]   copy the running program out (+ prints sha256)
#   ./lab program hash            running vs approved: MATCH / MISMATCH
#   ./lab program diff            unified diff approved -> running
# A real plant has no "./lab"; the point is the METHOD (export, hash, compare).
# ============================================================
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
LAB="$HERE/../../../lab"                      # the ./lab wrapper at the repo root
APPROVED="$HERE/../../../aquavia/images/ews/projects/aquavia_pumpstation/programs/pump_station_v3.st"

sha(){ if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

echo "== PLC 1 program integrity check =="

# 1) export the running program to a temp file
running=$(mktemp /tmp/plc1-running.XXXXXX.st)
# TODO 1: export PLC 1's running program into "$running".
#         Hint: "$LAB" program export "$running"   (it writes the file + prints info)
???  # <-- replace this line

# 2) hash both and compare
approved_hash=$(sha "$APPROVED")
running_hash=???                               # TODO 2: hash the file you exported

echo "approved: $approved_hash"
echo "running:  $running_hash"

if [ "$running_hash" = "$approved_hash" ]; then
    echo "OK - PLC 1 runs the approved program (pump_station_v3.st)"
    rc=0
else
    echo "CHANGED - PLC 1 does NOT run the approved program. What differs:"
    # TODO 3: show the differences between "$APPROVED" and "$running"
    #         Hint: diff -u "$APPROVED" "$running"   (or: "$LAB" program diff)
    ???  # <-- replace this line
    rc=2
fi

rm -f "$running"
exit $rc
