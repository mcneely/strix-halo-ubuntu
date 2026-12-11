#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"

mode=${1:-install}

module_loaded() {
    grep -q '^thunderbolt_ibverbs ' /proc/modules 2>/dev/null
}

ibverbs_built() {
    modinfo -k "$(uname -r)" -n thunderbolt_ibverbs >/dev/null 2>&1
}

# The package postinst ignores a failed DKMS build, and apt will not unpack a
# deb it already has. install always unpacks the downloaded release and
# compiles that source for the running kernel.
build_ibverbs_for_kernel() {
    kver=$(uname -r)
    src=$(dpkg -L thunderbolt-ibverbs-dkms 2>/dev/null | sed -n 's|/dkms.conf$||p' | head -1)
    [ -n "$src" ] && [ -f "$src/dkms.conf" ] || die "thunderbolt-ibverbs DKMS source is not installed"
    ver=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$src/dkms.conf" | head -1)
    [ -n "$ver" ] || die "PACKAGE_VERSION missing in $src/dkms.conf"
    echo "building thunderbolt-ibverbs $ver for $kver"

    log=$(mktemp)
    if dkms_install_kver "$ver" "$kver" >"$log" 2>&1; then
        rm -f "$log"
    elif [ -f "$src/kernel/compat/tb_service_probe.c" ]; then
        cat "$log" >&2
        rm -f "$log"
        die "dkms install thunderbolt-ibverbs/$ver failed for $kver"
    else
        root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
        if ! patch -d "$src" -p1 --forward --batch < "$root/patches/thunderbolt-ibverbs-linux-7.3.patch"; then
            cat "$log" >&2
            rm -f "$log"
            die "kernel compat patch failed against $src"
        fi
        rm -f "$log"
        dkms_install_kver "$ver" "$kver" \
            || die "dkms install thunderbolt-ibverbs/$ver failed for $kver after the kernel compat patch"
    fi
    depmod -a "$kver"
    ibverbs_built || die "thunderbolt_ibverbs is not in /lib/modules/$kver after dkms install"
}

ensure_ibverbs_built() {
    if ibverbs_built; then
        return 0
    fi
    build_ibverbs_for_kernel
}

dkms_install_kver() {
    ver=$1
    kver=$2
    dkms remove -m thunderbolt-ibverbs -v "$ver" -k "$kver" >/dev/null 2>&1 || true
    rm -rf "/var/lib/dkms/thunderbolt-ibverbs/$ver/build" \
        "/var/lib/dkms/thunderbolt-ibverbs/$ver/$kver"
    if ! dkms status -m thunderbolt-ibverbs -v "$ver" 2>/dev/null | grep -q .; then
        dkms add -m thunderbolt-ibverbs -v "$ver"
    fi
    dkms install -m thunderbolt-ibverbs -v "$ver" -k "$kver"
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
    if ! DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall --allow-downgrades \
        -o Dpkg::Options::=--force-confnew \
        "$work/thunderbolt-ibverbs-dkms.deb" "$work/usb4-rdma-provider.deb"; then
        echo "apt refused $(basename "$provider_url")" >&2
        exit 1
    fi
    if module_loaded; then
        modprobe -r thunderbolt_ibverbs || die "module loaded during install; refusing to leave it loaded"
    fi
    build_ibverbs_for_kernel
    echo "rdma installed. thunderbolt_ibverbs was not loaded."
    ;;
load-ibverbs)
    need_root load-ibverbs
    ensure_ibverbs_built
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
