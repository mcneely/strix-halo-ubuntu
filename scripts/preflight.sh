#!/bin/sh
set -eu
. "$(dirname "$0")/_shared/common.sh"
require_ubuntu_2610
kernel_ok
warn_flavour
print_pci

need_root "$@"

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
