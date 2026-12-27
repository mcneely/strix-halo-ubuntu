#!/bin/sh
# Clone this repo and check out master.
# Does not pipe a second downloaded script to a shell.
set -eu

STRIX_HALO_REPO=${STRIX_HALO_REPO:-https://github.com/mcneely/strix-halo-ubuntu.git}

. /etc/os-release
[ "${ID:-}" = "ubuntu" ] || {
    echo "ID is ${ID:-unknown}, want ubuntu" >&2
    exit 1
}
[ "${VERSION_ID:-}" = "26.10" ] || {
    echo "VERSION_ID is ${VERSION_ID:-unknown}, want 26.10" >&2
    exit 1
}
case "${VARIANT_ID:-}" in
    server|"")
        echo "Ubuntu Server 26.10: device access is the render and video groups."
        ;;
    *)
        echo "warning: VARIANT_ID is ${VARIANT_ID}, not server." >&2
        ;;
esac

sudo apt-get update
sudo apt-get install -y git ca-certificates make build-essential cmake ninja-build wget gpg

dest=${1:-"$HOME/strix-halo-ubuntu"}
mkdir -p "$(dirname "$dest")"
if [ ! -d "$dest/.git" ]; then
    git --depth=1 --branch=master "$STRIX_HALO_REPO" "$dest"
fi

git -C "$dest" remote set-url origin "$STRIX_HALO_REPO"
git -C "$dest" fetch origin master
git -C "$dest" checkout -B master FETCH_HEAD
rm -rf "$dest/.git"

make -C "$dest" all
echo "Finished building Strix Halo."
