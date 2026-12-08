#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"

mode=${1:-install}

module_loaded() {
    grep -q '^thunderbolt_ibverbs ' /proc/modules 2>/dev/null
}

daemon_running() {
    pgrep -x usb4-rdma-ctl >/dev/null 2>&1
}

case "$mode" in
install)
    if [ "$(id -u)" -ne 0 ]; then
        exec sudo --preserve-env=PREFIX,OPT,STATE "$0" install
    fi
    apt-get update
    apt_install rdma-core perftest build-essential dkms "linux-headers-$(uname -r)" \
        curl ca-certificates pkg-config
    if apt-cache show libfabric-dev >/dev/null 2>&1; then
        apt_install libfabric-dev
    fi

    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    dkms_url=$(gh_asset hellas-ai/thunderbolt-ibverbs 'thunderbolt-ibverbs-dkms_.*_all\.deb$')
    provider_url=$(gh_asset hellas-ai/thunderbolt-ibverbs 'usb4-rdma-provider_.*_amd64\.deb$' stonking)
    download "$dkms_url" "$work/thunderbolt-ibverbs-dkms.deb"
    download "$provider_url" "$work/usb4-rdma-provider.deb"
    if ! apt-get install -y "$work/thunderbolt-ibverbs-dkms.deb" "$work/usb4-rdma-provider.deb"; then
        echo "apt refused $(basename "$provider_url")" >&2
        exit 1
    fi
    if module_loaded; then
        modprobe -r thunderbolt_ibverbs || die "module loaded during install; refusing to leave it loaded"
    fi

    install -d -m 0755 "$SRC"
    tree="$SRC/usb4-rdma"
    if [ ! -d "$tree/.git" ]; then
        git clone https://github.com/han-minhee/usb4-rdma.git "$tree"
    else
        git -C "$tree" fetch origin
        git -C "$tree" reset --hard origin/HEAD
    fi

    # Distro rustc does not satisfy the workspace rust-version (1.100); use rustup.
    if [ ! -x "${HOME}/.cargo/bin/rustup" ]; then
        download https://sh.rustup.rs "$work/rustup-init.sh"
        sh "$work/rustup-init.sh" -y --default-toolchain none --profile minimal --no-modify-path
    fi
    channel=$(sed -n 's/^channel = "\(.*\)"/\1/p' "$tree/rust-toolchain.toml" | head -1)
    [ -n "$channel" ] || channel="1.100.0"
    "${HOME}/.cargo/bin/rustup" toolchain install "$channel" --profile minimal
    ( cd "$tree" && "${HOME}/.cargo/bin/rustup" run "$channel" cargo build --release )
    install -d -m 0755 "$PREFIX/bin" "$PREFIX/lib"
    if [ ! -x "$tree/target/release/usb4-rdma-ctl" ]; then
        die "usb4-rdma-ctl was not built"
    fi
    install -m 0755 "$tree/target/release/usb4-rdma-ctl" "$PREFIX/bin/usb4-rdma-ctl"
    find "$tree/target/release" -name 'libusb4_rpc.so' -o -name 'librccl-net-usb4.so' -o -name 'libnccl-net-usb4.so' \
        | while read -r so; do
            install -m 0755 "$so" "$PREFIX/lib/$(basename "$so")"
        done
    echo "rdma installed. neither stack was left loaded."
    ;;
load-ibverbs)
    if [ "$(id -u)" -ne 0 ]; then
        exec sudo -- "$0" load-ibverbs
    fi
    if daemon_running; then
        die "usb4-rdma-ctl is running; refusing to load thunderbolt_ibverbs"
    fi
    modprobe thunderbolt_ibverbs \
        profile=linux_perf \
        bind_services=1 \
        allocate_rings=1 \
        start_rings=1 \
        negotiate_native=1 \
        enable_tunnels=1 \
        register_verbs=1
    ;;
load-usb4)
    if [ "$(id -u)" -ne 0 ]; then
        exec sudo -- "$0" load-usb4
    fi
    if module_loaded; then
        die "thunderbolt_ibverbs is loaded; refusing to start usb4-rdma-ctl"
    fi
    command -v usb4-rdma-ctl >/dev/null || die "usb4-rdma-ctl is not installed"
    usb4-rdma-ctl serve
    ;;
*)
    die "unknown rdma mode: $mode"
    ;;
esac
