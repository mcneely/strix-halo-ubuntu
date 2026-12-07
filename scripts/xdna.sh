#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"
require_ubuntu_2610

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
fi

dpkg -s linux-firmware-amd-misc >/dev/null 2>&1 \
    || die "linux-firmware-amd-misc is not installed; run make host first"
if ! modprobe -n amdxdna 2>/dev/null; then
    die "inbox amdxdna is not loadable on $(uname -r)"
fi

install -d -m 0755 "$SRC"
tree="$SRC/xdna-driver"
if [ ! -d "$tree/.git" ]; then
    git clone --recursive https://github.com/amd/xdna-driver.git "$tree"
else
    git -C "$tree" fetch --recurse-submodules origin
    git -C "$tree" pull --ff-only --recurse-submodules
fi

if [ -x "$tree/tools/amdxdna_deps.sh" ]; then
    DEBIAN_FRONTEND=noninteractive "$tree/tools/amdxdna_deps.sh"
fi
( cd "$tree/build" && ./build.sh -release )

plugin=$(find "$tree/build/Release" -name 'xrt_plugin*amdxdna.deb' -print -quit)
[ -n "$plugin" ] || die "XRT plugin deb was not produced"
# The plugin deb postinst DKMS-loads amdxdna and would replace the inbox module.
extract=$(mktemp -d)
dpkg-deb -x "$plugin" "$extract"
if [ -d "$extract/opt/xilinx/xrt" ]; then
    install -d -m 0755 /opt/xilinx
    cp -a "$extract/opt/xilinx/xrt" /opt/xilinx/
fi
rm -rf "$extract"
echo "XRT shim extracted. Inbox amdxdna was not replaced."

if [ -e /dev/accel/accel0 ]; then
    group=$(stat -c '%G' /dev/accel/accel0)
    [ "$group" = "render" ] || die "/dev/accel/accel0 group is $group, want render"
else
    echo "warning: /dev/accel/accel0 is not present"
fi
