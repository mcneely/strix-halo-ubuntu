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

net_active() {
    if grep -q '^thunderbolt_net ' /proc/modules 2>/dev/null; then
        return 0
    fi
    if [ -d /sys/class/net/thunderbolt0 ] || [ -d /sys/class/net/thunderbolt1 ]; then
        return 0
    fi
    return 1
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
    make -C "$tree" dkms-add
    make -C "$tree" dkms-build
    make -C "$tree" dkms-install
    depmod -a "$(uname -r)"
    ibverbs_built || die "thunderbolt_ibverbs is not in /lib/modules/$(uname -r) after dkms install"
}

write_load_config() {
    addr=${TBV_ADDR:-192.168.240.1}
    install -d -m 0755 /etc/modprobe.d /etc/modules-load.d /etc/NetworkManager/conf.d
    cat > /etc/modprobe.d/thunderbolt-ibverbs.conf <<EOF
blacklist thunderbolt_net
options thunderbolt_ibverbs roce_netdev=tbv0
EOF
    printf '%s\n' thunderbolt_ibverbs > /etc/modules-load.d/thunderbolt-ibverbs.conf
    cat > /etc/NetworkManager/conf.d/thunderbolt-ibverbs.conf <<'EOF'
[keyfile]
unmanaged-devices=*,except:interface-name:tbv0
EOF
    apt_install network-manager
    if ! nmcli -g connection.id connection show tbv0 >/dev/null 2>&1; then
        nmcli connection add type dummy ifname tbv0 con-name tbv0 \
            ipv4.method manual ipv4.addresses "${addr}/24" ipv6.method disabled
    fi
    rule_src=/usr/lib/udev/rules.d/60-rdma-persistent-naming.rules
    rule_dst=/etc/udev/rules.d/60-rdma-persistent-naming.rules
    if [ -f "$rule_dst" ]; then
        :
    elif [ -f "$rule_src" ]; then
        install -d -m 0755 /etc/udev/rules.d
        cp "$rule_src" "$rule_dst"
    else
        die "rdma persistent naming rules are not installed"
    fi
    if grep -q 'KERNEL!="usb4_rdma\*"' "$rule_dst"; then
        :
    elif grep -q 'KERNEL!="hfi1\*", PROGRAM="rdma_rename %k NAME_FALLBACK"' "$rule_dst"; then
        sed -i 's/KERNEL!="hfi1\*", PROGRAM="rdma_rename %k NAME_FALLBACK"/KERNEL!="hfi1*", KERNEL!="usb4_rdma*", PROGRAM="rdma_rename %k NAME_FALLBACK"/' "$rule_dst"
    else
        die "udev rule in $rule_dst does not match the expected rdma_rename line"
    fi
}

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
    echo "rdma installed from donnerkeule ${DONNERKEULE_REV}. thunderbolt_ibverbs was not loaded. thunderbolt_net was not blacklisted."
    ;;
load-ibverbs)
    need_root load-ibverbs
    if net_active; then
        die "thunderbolt_net or thunderbolt0/1 is active. StrixFold uses that driver. Refusing to load thunderbolt_ibverbs."
    fi
    if ! ibverbs_built; then
        die "thunderbolt_ibverbs is not built. Run: make rdma"
    fi
    write_load_config
    modprobe thunderbolt_ibverbs
    ;;
*)
    die "unknown rdma mode: $mode"
    ;;
esac
