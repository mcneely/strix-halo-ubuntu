#!/bin/bash
# Runs make all inside the disposable test VM. Refuses to run anywhere else.
set -u

if [ "${STRIX_GUEST:-}" != "1" ]; then
    echo "guest-run.sh refuses to run outside the test VM" >&2
    exit 1
fi

srv=${GUEST_SRV:-/srv}
cd "$srv"

chmod +x setup.sh scripts/*.sh 2>/dev/null || true

echo "=== guest: make help ==="
make help || true

echo "=== guest: make all ==="
rc=0
make all || rc=$?
if [ "$rc" -eq 0 ]; then
    echo "GUEST-RESULT: PASS"
else
    echo "GUEST-RESULT: FAIL (make all rc=$rc)"
fi
sync
sleep 2
poweroff -f
