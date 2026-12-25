#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"

# Donnerkeule publishes no GitHub release and no tags. The module is built
# from this commit. Do not follow a branch name.
DONNERKEULE_URL=https://github.com/neuhaus/donnerkeule.git
DONNERKEULE_REV=0d38536259aba36563df7e8e831da7d35e6cb5b9

mode=${1:-install}

module_loaded() {
    grep -q '^thunderbolt_ibverbs ' /proc/modules 2>/dev/null
}

ibverbs_built() {
    modinfo -k "$(uname -r)" -n thunderbolt_ibverbs >/dev/null 2>&1
}

install_provider() {
    # The fork does not publish usb4-rdma-provider. Its README points at
    # hellas-ai/thunderbolt-ibverbs release debs for that userspace package.
    # The latest release (v0.3.4) has no stonking build; skip jammy and noble
    # names and take the unsuffixed amd64 deb.
    provider_work=$(mktemp -d)
    provider_url=$(gh_asset hellas-ai/thunderbolt-ibverbs 'usb4-rdma-provider_.*_amd64\.deb$')
    download "$provider_url" "$provider_work/usb4-rdma-provider.deb"
    deb_readable "$provider_work/usb4-rdma-provider.deb"
    DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall --allow-downgrades \
        -o Dpkg::Options::=--force-confnew \
        "$provider_work/usb4-rdma-provider.deb" \
        || die "apt refused the usb4-rdma-provider deb"
    rm -rf "$provider_work"
}

install_module() {
    tree=$SRC/donnerkeule
    install -d -m 0755 "$SRC"
    if [ ! -d "$tree/.git" ]; then
        git init "$tree"
        git -C "$tree" remote add origin "$DONNERKEULE_URL"
    fi
    git -C "$tree" remote set-url origin "$DONNERKEULE_URL"
    git -C "$tree" fetch --depth 1 origin "$DONNERKEULE_REV"
    git -C "$tree" checkout --detach FETCH_HEAD
    got=$(git -C "$tree" rev-parse HEAD)
    [ "$got" = "$DONNERKEULE_REV" ] || die "donnerkeule HEAD is $got, want $DONNERKEULE_REV"
    # Do not run `make dkms-version`: it rewrites PACKAGE_VERSION via git describe.
    make -C "$tree" dkms-remove >/dev/null 2>&1 || true
    install_strix_halo "$tree"
    depmod -a "$(uname -r)"
    ibverbs_built || die "thunderbolt_ibverbs is not in /lib/modules/$(uname -r) after dkms install"
}

# tools/install-strix-halo.sh at DONNERKEULE_REV. No flags: ringfix stays on,
# and USB4 H2H stays on so that script skips every board except AXB35-02.
# It does not load thunderbolt_ibverbs. This repo does not edit GRUB, so the
# tested amd_iommu / amdgpu.gttsize / ttm.pages_limit boot line is not applied.
install_strix_halo() {
    local tree script
    tree=$1
    script=$tree/tools/install-strix-halo.sh
    [ -f "$script" ] || die "donnerkeule ${DONNERKEULE_REV} is missing tools/install-strix-halo.sh"
    bash "$script"
}

if [ "${RDMA_SOURCE_ONLY:-}" != 1 ]; then
case "$mode" in
install)
    need_root install
    apt-get update
    apt_install build-essential dkms git kmod "linux-headers-$(uname -r)" \
        rdma-core perftest curl ca-certificates
    install_provider
    if module_loaded; then
        # modprobe -r also tries to remove ib_uverbs, and that fails while any
        # RDMA client still has it open. Remove only thunderbolt_ibverbs.
        if ! rmmod thunderbolt_ibverbs; then
            die "thunderbolt_ibverbs is loaded and could not be removed. Close whatever is using it, then rerun make rdma."
        fi
    fi
    install_module
    echo "rdma installed from donnerkeule ${DONNERKEULE_REV} via tools/install-strix-halo.sh (thunderbolt-ringfix; USB4 H2H only when the board is AXB35-02). thunderbolt_ibverbs was not loaded. thunderbolt_net was not blacklisted. The kernel command line was not changed."
    ;;
*)
    die "unknown rdma mode: $mode"
    ;;
esac
fi
