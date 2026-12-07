#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"
require_ubuntu_2610
kernel_ok

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
fi

apt-get update
pkgs="build-essential cmake ninja-build git ca-certificates wget gpg \
    mesa-vulkan-drivers libvulkan-dev python3 python3-venv python3-pip \
    linux-firmware linux-headers-$(uname -r)"
if apt-cache show glslc >/dev/null 2>&1; then
    pkgs="$pkgs glslc"
elif apt-cache show shaderc >/dev/null 2>&1; then
    pkgs="$pkgs shaderc"
else
    die "neither glslc nor shaderc is in the Ubuntu archive"
fi
# shellcheck disable=SC2086
apt_install $pkgs

install -d -m 0755 "$STATE" "$OPT" "$SRC"

if ! getent group render >/dev/null; then
    groupadd --system render
fi
if ! getent group video >/dev/null; then
    groupadd --system video
fi
target_user="${SUDO_USER:-${USER:-root}}"
if [ "$target_user" != "root" ]; then
    usermod -aG render,video "$target_user"
fi

added=0
install -d -m 0755 /lib/firmware/amdgpu
for blob in gc_11_5_0_mes_2.bin gc_11_5_1_mes_2.bin; do
    fw_path="/lib/firmware/amdgpu/$blob"
    if [ -f "$fw_path" ]; then
        echo "firmware present $fw_path"
        continue
    fi
    tmp=$(mktemp)
    download "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/amdgpu/$blob" "$tmp"
    install -m 0644 "$tmp" "$fw_path"
    rm -f "$tmp"
    added=1
    echo "firmware added $fw_path"
done
if [ "$added" -eq 1 ] && command -v update-initramfs >/dev/null; then
    update-initramfs -u
fi
echo "host done. GRUB was not modified. Re-login so the render and video groups apply. Ubuntu Server has no seat ACL for /dev/kfd."
