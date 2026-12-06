#!/bin/sh
set -eu
fail() {
    echo "install-files: $*" >&2
    exit 1
}

find /host/usr/local -type f -name llama-cli -print -quit | grep -q . \
    || fail "llama-cli is not under /usr/local"
[ -d /host/opt/strix-halo/mlx ] || fail "MLX tree is missing"
if grep -q '^Package: python3-torch-rocm$' /host/dpkg-status; then
    fail "python3-torch-rocm is installed"
fi
grep -q '^Package: thunderbolt-ibverbs-dkms$' /host/dpkg-status \
    || fail "thunderbolt-ibverbs-dkms is not installed"
if grep -q '^thunderbolt_ibverbs ' /host/proc-modules; then
    fail "thunderbolt_ibverbs is loaded"
fi
echo "install-files: ok"
