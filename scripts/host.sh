#!/bin/sh
set -eu
. "$(dirname "$0")/_shared/common.sh"

# Appends the low-latency kernel args to GRUB_CMDLINE_LINUX, preserving any
# existing value. Missing tokens are appended; tokens already present are left.
set_cmdline_extras() {
    local grub_default token cur esc newline
    grub_default=${HOST_GRUB_DEFAULT:-/etc/default/grub}
    [ -f "$grub_default" ] || die "grub default file not found: $grub_default"
    if grep -q '^GRUB_CMDLINE_LINUX=' "$grub_default"; then
        cur=$(sed -n 's/^GRUB_CMDLINE_LINUX=\"\(.*\)\"$/\1/p' "$grub_default" | head -1)
    else
        cur=
    fi
    for token in processor.max_cstate=2 pcie_aspm=off; do
        case "$cur" in
            *"$token"*) : ;;
            *) cur="${cur:+$cur }$token" ;;
        esac
    done
    newline="GRUB_CMDLINE_LINUX=\"${cur}\""
    esc=$(printf '%s' "$newline" | sed -e 's/[\\&|]/\\&/g')
    if grep -q '^GRUB_CMDLINE_LINUX=' "$grub_default"; then
        sed -i "s|^GRUB_CMDLINE_LINUX=.*|${esc}|" "$grub_default"
    else
        printf '%s\n' "$newline" >> "$grub_default"
    fi
    grep '^GRUB_CMDLINE_LINUX=' "$grub_default"
}

# Replaces GRUB_CMDLINE_LINUX_DEFAULT and appends the low-latency kernel
# args to GRUB_CMDLINE_LINUX. Does not set amd_iommu.
set_grub_cmdline() {
    local grub_default grub_cfg cmdline count
    grub_default=${HOST_GRUB_DEFAULT:-/etc/default/grub}
    grub_cfg=${HOST_GRUB_CFG:-/boot/grub/grub.cfg}
    cmdline='quiet amdgpu.gttsize=126976 ttm.pages_limit=32505856'
    [ -f "$grub_default" ] || die "grub default file not found: $grub_default"
    if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$grub_default"; then
        sed -i "s/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT=\"${cmdline}\"/" "$grub_default"
    else
        printf 'GRUB_CMDLINE_LINUX_DEFAULT="%s"\n' "$cmdline" >> "$grub_default"
    fi
    grep '^GRUB_CMDLINE_LINUX_DEFAULT=' "$grub_default"
    set_cmdline_extras
    update-grub
    count=$(grep -c gttsize "$grub_cfg" 2>/dev/null || true)
    [ -n "$count" ] || count=0
    [ "$count" -gt 0 ] || die "gttsize is not in $grub_cfg"
}

# Writes the low-latency sysctl drop-in. /etc/sysctl.conf is left alone.
# tcp_low_latency is removed in newer kernels; the line stays as requested
# and is applied best-effort, with a warning if the kernel has no such key.
set_sysctl_conf() {
    local conf
    conf=${HOST_SYSCTL_CONF:-/etc/sysctl.d/99-lowlatency.conf}
    install -d -m 0755 "$(dirname "$conf")"
    cat > "$conf" <<'EOF'
# Approximate time in us to busy loop waiting for packets on device queue
net.core.busy_read = 100
net.core.busy_poll = 100

# Instructs the TCP stack to prefer low latency over throughput
# (removed in Linux ~4.14+; ignored there)
net.ipv4.tcp_low_latency = 1

# Enables TCP Fast Open on both client and server side
net.ipv4.tcp_fastopen = 3
EOF
    chmod 0644 "$conf"
    echo "sysctl drop-in written: $conf"
    sysctl -p "$conf" >/dev/null 2>&1 || echo "warning: some keys in $conf could not be applied now (e.g. tcp_low_latency); they remain in the file and apply at boot" >&2
}

if [ "${HOST_SOURCE_ONLY:-}" != 1 ]; then
require_ubuntu_2610
kernel_ok

need_root "$@"

install -d -m 0755 "$STATE" "$OPT" "$SRC"

if ! getent group render >/dev/null; then
    groupadd --system render
fi
if ! getent group video >/dev/null; then
    groupadd --system video
fi
target_user="${SUDO_USER:-${USER:-root}}"
if [ "$target_user" != "root" ]; then
    usermod -aG render,video "$target_user"
fi

added=0
install -d -m 0755 /lib/firmware/amdgpu
for blob in gc_11_5_0_mes_2.bin gc_11_5_1_mes_2.bin; do
    fw_path="/lib/firmware/amdgpu/$blob"
    if [ -f "$fw_path" ]; then
        echo "firmware present $fw_path"
        continue
    fi
    tmp=$(mktemp)
    download "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/amdgpu/$blob" "$tmp"
    install -m 0644 "$tmp" "$fw_path"
    rm -f "$tmp"
    added=1
    echo "firmware added $fw_path"
done
if [ "$added" -eq 1 ] && command -v update-initramfs >/dev/null; then
    update-initramfs -u
fi
set_grub_cmdline
set_sysctl_conf
echo "host done. GRUB_CMDLINE_LINUX_DEFAULT is quiet amdgpu.gttsize=126976 ttm.pages_limit=32505856; GRUB_CMDLINE_LINUX carries processor.max_cstate=2 pcie_aspm=off; the low-latency sysctl drop-in is in /etc/sysctl.d/. Re-login so the render and video groups apply. Ubuntu Server has no seat ACL for /dev/kfd."
shutdown -hr now
fi
