#!/bin/sh
# StrixFold packaging for Ubuntu, from docs/GETTING-STARTED.md.
# NetworkManager profiles are the non-ifupdown path in that doc.
# Does not edit GRUB and does not install Debian rex packages.
#
# setup  packages, pinned Zig 0.17.0, clone. Does not bring links up.
# venv   fails closed: Ubuntu 26.10 publishes no python3.13 package.
# build  not part of make all.
set -eu
. "$(dirname "$0")/_shared/common.sh"

mode=${1:-setup}
ZIG_VERSION=0.17.0https://pikvm.mcneely.lan/kvm/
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
    echo "strixfold setup installed under $home. Links are not up. make thunderbolt-net runs thunderbolt.sh net and refuses while thunderbolt_ibverbs is configured. strixfold.sh venv fails closed without python3.13."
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
    die "unknown strixfold mode: $mode (want setup|venv|build)"
    ;;
esac
