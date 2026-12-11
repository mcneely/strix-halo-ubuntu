#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"

mode=${1:-install}

module_loaded() {
    grep -q '^thunderbolt_ibverbs ' /proc/modules 2>/dev/null
}

case "$mode" in
install)
    need_root install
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
    echo "rdma installed. thunderbolt_ibverbs was not loaded."
    ;;
load-ibverbs)
    need_root load-ibverbs
    modprobe thunderbolt_ibverbs \
        profile=linux_perf \
        bind_services=1 \
        allocate_rings=1 \
        start_rings=1 \
        negotiate_native=1 \
        enable_tunnels=1 \
        register_verbs=1
    ;;
*)
    die "unknown rdma mode: $mode"
    ;;
esac
