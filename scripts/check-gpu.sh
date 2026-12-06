#!/bin/sh
set -eu
if [ -n "${HSA_OVERRIDE_GFX_VERSION:-}" ]; then
    echo "HSA_OVERRIDE_GFX_VERSION must not be set" >&2
    exit 1
fi
command -v rocminfo >/dev/null 2>&1 || {
    echo "rocminfo is not in this image" >&2
    exit 1
}
command -v hipconfig >/dev/null 2>&1 || {
    echo "hipconfig is not in this image" >&2
    exit 1
}
rocminfo | grep -q gfx1151 || {
    echo "rocminfo did not list gfx1151" >&2
    exit 1
}
hipconfig | grep -q '7\.17' || {
    echo "hipconfig is not 7.17" >&2
    exit 1
}
echo "gpu: ok"
