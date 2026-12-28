#!/bin/sh
# thunderbolt_ibverbs and thunderbolt_net. They cannot both hold the USB4 rings.
#
#   ibverbs  blacklist thunderbolt_net and load thunderbolt_ibverbs.
#            Refuses while thunderbolt_net or thunderbolt0/1 is up.
#   net      load thunderbolt_net and configure thunderbolt0/1.
#            Refuses while thunderbolt_ibverbs is loaded or its modprobe file exists.
#   toggle   tear down whichever side is active, then start the other.
#
# Does not edit GRUB. TB_ETCDIR and TB_SYS_CLASS_NET, when set, redirect
# /etc and /sys/class/net (tests only).
set -eu
. "$(dirname "$0")/_shared/common.sh"

mode=${1:-toggle}

etc_file() {
    local rel
    rel=$1
    if [ -n "${TB_ETCDIR:-}" ]; then
        printf '%s/%s\n' "$TB_ETCDIR" "$rel"
    else
        printf '/etc/%s\n' "$rel"
    fi
}

sys_net() {
    printf '%s\n' "${TB_SYS_CLASS_NET:-/sys/class/net}"
}

module_loaded() {
    grep -q '^thunderbolt_ibverbs ' /proc/modules 2>/dev/null
}

net_module_loaded() {
    grep -q '^thunderbolt_net ' /proc/modules 2>/dev/null
}

net_active() {
    if net_module_loaded; then
        return 0
    fi
    if [ -d "$(sys_net)/thunderbolt0" ] || [ -d "$(sys_net)/thunderbolt1" ]; then
        return 0
    fi
    return 1
}

ibverbs_configured() {
    if module_loaded; then
        return 0
    fi
    if [ -f "$(etc_file modprobe.d/thunderbolt-ibverbs.conf)" ]; then
        return 0
    fi
    return 1
}

ibverbs_built() {
    modinfo -k "$(uname -r)" -n thunderbolt_ibverbs >/dev/null 2>&1
}

have_links() {
    [ -d "$(sys_net)/thunderbolt0" ] && [ -d "$(sys_net)/thunderbolt1" ]
}

node_ips() {
    case "${STRIX_NODE:-0}" in
        0) ip_a=10.40.0.1; ip_b=10.40.1.1 ;;
        1) ip_a=10.40.0.2; ip_b=10.40.1.2 ;;
        *) die "STRIX_NODE must be 0 or 1" ;;
    esac
}

# net | ibverbs | off. The two drivers cannot be loaded together.
toggle_target() {
    if ibverbs_configured; then
        printf '%s\n' net
    elif net_active; then
        printf '%s\n' ibverbs
    else
        printf '%s\n' off
    fi
}

rm_ibverbs() {
    if module_loaded; then
        # modprobe -r also tries to remove ib_uverbs, and that fails while any
        # RDMA client still has it open. Remove only thunderbolt_ibverbs.
        if ! rmmod thunderbolt_ibverbs; then
            die "thunderbolt_ibverbs is loaded and could not be removed. Close whatever is using it, then rerun."
        fi
    fi
}

release_ibverbs() {
    local conf
    rm_ibverbs
    for conf in \
        modprobe.d/thunderbolt-ibverbs.conf \
        modules-load.d/thunderbolt-ibverbs.conf \
        NetworkManager/conf.d/thunderbolt-ibverbs.conf
    do
        rm -f "$(etc_file "$conf")"
    done
}

down_nm() {
    local name
    name=$1
    if nmcli -g connection.id connection show "$name" >/dev/null 2>&1; then
        nmcli connection down "$name" || true
    fi
}

release_net() {
    down_nm usb4-a
    down_nm usb4-b
    if net_module_loaded; then
        if ! rmmod thunderbolt_net; then
            die "thunderbolt_net is loaded and could not be removed. Close whatever is using thunderbolt0/1, then rerun."
        fi
    fi
    rm -f "$(etc_file NetworkManager/conf.d/strixfold.conf)"
    if [ -d "$(sys_net)/thunderbolt0" ] || [ -d "$(sys_net)/thunderbolt1" ]; then
        die "thunderbolt0/1 still present after unloading thunderbolt_net"
    fi
}

write_load_config() {
    local addr rule_src rule_dst
    addr=${TBV_ADDR:-192.168.240.1}
    install -d -m 0755 \
        "$(dirname "$(etc_file modprobe.d/thunderbolt-ibverbs.conf)")" \
        "$(dirname "$(etc_file modules-load.d/thunderbolt-ibverbs.conf)")" \
        "$(dirname "$(etc_file NetworkManager/conf.d/thunderbolt-ibverbs.conf)")"
    cat > "$(etc_file modprobe.d/thunderbolt-ibverbs.conf)" <<EOF
blacklist thunderbolt_net
options thunderbolt_ibverbs roce_netdev=tbv0
EOF
    printf '%s\n' thunderbolt_ibverbs > "$(etc_file modules-load.d/thunderbolt-ibverbs.conf)"
    cat > "$(etc_file NetworkManager/conf.d/thunderbolt-ibverbs.conf)" <<'EOF'
[keyfile]
unmanaged-devices=*,except:interface-name:tbv0
EOF
    apt_install network-manager
    if ! nmcli -g connection.id connection show tbv0 >/dev/null 2>&1; then
        nmcli connection add type dummy ifname tbv0 con-name tbv0 \
            ipv4.method manual ipv4.addresses "${addr}/24" ipv6.method disabled
    fi
    rule_src=/usr/lib/udev/rules.d/60-rdma-persistent-naming.rules
    rule_dst=$(etc_file udev/rules.d/60-rdma-persistent-naming.rules)
    if [ -f "$rule_dst" ]; then
        :
    elif [ -f "$rule_src" ]; then
        install -d -m 0755 "$(dirname "$rule_dst")"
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

load_ibverbs() {
    if net_active; then
        die "thunderbolt_net or thunderbolt0/1 is active. Refusing to load thunderbolt_ibverbs. Run: thunderbolt.sh toggle"
    fi
    if ! ibverbs_built; then
        die "thunderbolt_ibverbs is not built. Run: make rdma"
    fi
    write_load_config
    modprobe thunderbolt_ibverbs
    echo "thunderbolt_ibverbs loaded. thunderbolt_net is blacklisted."
}

load_net() {
    if ibverbs_configured; then
        die "thunderbolt_ibverbs is configured. That configuration blacklists thunderbolt_net. Refusing to bring the links up. Run: thunderbolt.sh toggle"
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
    install -d -m 0755 "$(dirname "$(etc_file NetworkManager/conf.d/strixfold.conf)")"
    cat > "$(etc_file NetworkManager/conf.d/strixfold.conf)" <<'EOF'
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
    echo "thunderbolt_net configured for STRIX_NODE=${STRIX_NODE:-0} (${ip_a}, ${ip_b})."
}

toggle() {
    case "$(toggle_target)" in
        net)
            release_ibverbs
            load_net
            ;;
        ibverbs)
            release_net
            load_ibverbs
            ;;
        off)
            release_ibverbs
            release_net
            echo "thunderbolt_ibverbs and thunderbolt_net are released."
            ;;
        *)
            die "unknown thunderbolt side"
            ;;
    esac
}

if [ "${THUNDERBOLT_SOURCE_ONLY:-}" != 1 ]; then
case "$mode" in
ibverbs)
    need_root ibverbs
    load_ibverbs
    ;;
net)
    need_root net
    load_net
    ;;
toggle)
    need_root toggle
    toggle
    ;;
*)
    die "unknown thunderbolt mode: $mode (want ibverbs|net|toggle)"
    ;;
esac
fi
