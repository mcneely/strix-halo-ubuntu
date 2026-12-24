#!/bin/sh
# StrixFold packaging for Ubuntu, from docs/GETTING-STARTED.md.
# NetworkManager profiles are the non-ifupdown path in that doc.
# Does not edit GRUB and does not install Debian rex packages.
#
# setup  packages, pinned Zig 0.17.0, clone. Does not bring links up.
# up     thunderbolt0/1 profiles. Refuses while thunderbolt_ibverbs is configured.
# venv   fails closed: Ubuntu 26.10 publishes no python3.13 package.
# build  not part of make all.
set -eu
. "$(dirname "$0")/common.sh"

mode=${1:-setup}
ZIG_VERSION=0.17.0
ZIG_SHA256=1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026
ZIG_URL=https://ziglang.org/download/0.17.0/zig-x86_64-linux-0.17.0.tar.xz
REPO_URL=https://github.com/Shoestring-dev/StrixFold.git

invoke_home() {
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        getent passwd "$SUDO_USER" | cut -d: -f6
    else
        printf '%s\n' "$HOME"
    fi
}

own() {
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        chown -R "$SUDO_USER:" "$@"
    fi
}

ibverbs_configured() {
    if grep -q '^thunderbolt_ibverbs ' /proc/modules 2>/dev/null; then
        return 0
    fi
    if [ -f /etc/modprobe.d/thunderbolt-ibverbs.conf ]; then
        return 0
    fi
    return 1
}

have_links() {
    [ -d /sys/class/net/thunderbolt0 ] && [ -d /sys/class/net/thunderbolt1 ]
}

node_ips() {
    case "${STRIX_NODE:-0}" in
        0) ip_a=10.40.0.1; ip_b=10.40.1.1 ;;
        1) ip_a=10.40.0.2; ip_b=10.40.1.2 ;;
        *) die "STRIX_NODE must be 0 or 1" ;;
    esac
}

case "$mode" in
setup)
    need_root setup
    home=$(invoke_home)
    apt-get update
    apt_install git rsync wget curl python3-venv ca-certificates
    if ! getent group render >/dev/null; then
        groupadd --system render
    fi
    if ! getent group video >/dev/null; then
        groupadd --system video
    fi
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        usermod -aG render,video "$SUDO_USER"
    fi

    if [ ! -x "$home/opt/zig/zig" ]; then
        work=$(mktemp -d)
        name="zig-x86_64-linux-${ZIG_VERSION}.tar.xz"
        download "$ZIG_URL" "$work/$name"
        (
            cd "$work"
            echo "${ZIG_SHA256}  ${name}" | sha256sum -c --status
        ) || die "zig sha256 mismatch"
        install -d -m 0755 "$home/opt"
        tar -C "$home/opt" -xf "$work/$name"
        ln -sfn "zig-x86_64-linux-${ZIG_VERSION}" "$home/opt/zig"
        own "$home/opt/zig-x86_64-linux-${ZIG_VERSION}"
        if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
            chown -h "$SUDO_USER:" "$home/opt/zig"
        fi
        rm -rf "$work"
    fi
    "$home/opt/zig/zig" version >/dev/null

    if [ ! -d "$home/tfp/src/TensorFold/.git" ]; then
        install -d -m 0755 "$home/tfp/src"
        git clone "$REPO_URL" "$home/tfp/src/TensorFold"
        own "$home/tfp"
    fi
    echo "strixfold setup installed under $home. Links are not up. make strixfold-up brings them up and refuses while thunderbolt_ibverbs is configured. strixfold.sh venv fails closed without python3.13."
    ;;
up)
    need_root up
    if ibverbs_configured; then
        die "thunderbolt_ibverbs is configured. That configuration blacklists thunderbolt_net. Refusing to bring StrixFold links up."
    fi
    modprobe thunderbolt_net || true
    if ! have_links; then
        echo "thunderbolt interfaces:" >&2
        ip -br link 2>/dev/null | grep -i thunderbolt >&2 || true
        die "thunderbolt0 and thunderbolt1 are not both present"
    fi
    node_ips
    apt-get update
    apt_install network-manager
    install -d -m 0755 /etc/NetworkManager/conf.d
    cat > /etc/NetworkManager/conf.d/strixfold.conf <<'EOF'
[keyfile]
unmanaged-devices=*,except:interface-name:thunderbolt0,except:interface-name:thunderbolt1
EOF
    if ! nmcli -g connection.id connection show usb4-a >/dev/null 2>&1; then
        nmcli con add type ethernet ifname thunderbolt0 con-name usb4-a \
            ipv4.method manual ipv4.addresses "${ip_a}/24" ethernet.mtu 1500 ipv6.method disabled
    fi
    if ! nmcli -g connection.id connection show usb4-b >/dev/null 2>&1; then
        nmcli con add type ethernet ifname thunderbolt1 con-name usb4-b \
            ipv4.method manual ipv4.addresses "${ip_b}/24" ethernet.mtu 1500 ipv6.method disabled
    fi
    echo "strixfold links configured for STRIX_NODE=${STRIX_NODE:-0} (${ip_a}, ${ip_b})."
    ;;
venv)
    if ! command -v python3.13 >/dev/null 2>&1; then
        die "python3.13 is not on PATH. Ubuntu 26.10 python3 is 3.14.7-3 and the stonking archive has no python3.13 package. StrixFold's input lock requires Python 3.13. Not using python3."
    fi
    die "python3.13 is present, but the locked input install expects Debian 13's python3.13 layout. Refusing to guess a venv."
    ;;
build)
    die "strixfold build is not part of make all. It needs the gfx1151 GPU and the Python 3.13 input venv, which Ubuntu 26.10 does not provide."
    ;;
*)
    die "unknown strixfold mode: $mode (want setup|up|venv|build)"
    ;;
esac
