#!/bin/sh
# Clone this repo at a pinned ref and run the installer, then the install test.
# Does not pipe a second downloaded script to a shell.
set -eu
STRIX_HALO_REPO=https://github.com/mcneely/strix-halo-ubuntu.git
STRIX_HALO_REF=refs/heads/master

if [ -z "${STRIX_HALO_REPO:-}" ] || [ -z "${STRIX_HALO_REF:-}" ]; then
    echo "Set STRIX_HALO_REPO to the git URL and STRIX_HALO_REF to a tag or full SHA." >&2
    echo "REF must not be a floating branch." >&2
    exit 1
fi
case "$STRIX_HALO_REF" in
    main|master|HEAD)
        echo "STRIX_HALO_REF must be a tag or full SHA, not $STRIX_HALO_REF" >&2
        exit 1
        ;;
esac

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

if ! command -v git >/dev/null 2>&1 || ! command -v update-ca-certificates >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y git ca-certificates make build-essential cmake ninja-build wget gpg
fi

dest=${1:-"$HOME/src/strix-halo-ubuntu"}
mkdir -p "$(dirname "$dest")"
if [ ! -d "$dest/.git" ]; then
    git clone "$STRIX_HALO_REPO" "$dest"
fi
git -C "$dest" remote set-url origin "$STRIX_HALO_REPO"
git -C "$dest" fetch origin "$STRIX_HALO_REF"
git -C "$dest" checkout --detach FETCH_HEAD

make -C "$dest" all
make -C "$dest" test
