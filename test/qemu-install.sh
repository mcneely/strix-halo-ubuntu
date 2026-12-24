#!/bin/sh
# Host packages for `make test`. Not part of `make all`.
# Does not change /dev/kvm permissions.
set -eu

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y qemu-system-x86 qemu-utils xorriso curl python3

user=${SUDO_USER:-}
if [ -n "$user" ] && [ "$user" != "root" ] && getent group kvm >/dev/null; then
    if ! id -nG "$user" | tr ' ' '\n' | grep -qx kvm; then
        usermod -aG kvm "$user"
        echo "added $user to group kvm. Open a new login before make test."
    fi
fi

echo "qemu test host packages installed. make test does not install packages."
