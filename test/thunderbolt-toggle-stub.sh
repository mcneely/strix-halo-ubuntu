#!/bin/sh
# Logic test for scripts/thunderbolt.sh toggle. Does not load either driver.
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin" "$work/etc/modprobe.d" "$work/etc/modules-load.d" "$work/etc/NetworkManager/conf.d"
cat > "$work/bin/rmmod" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$CMD_LOG"
exit 0
EOF
cat > "$work/bin/nmcli" <<'EOF'
#!/bin/sh
case "$1" in
    -g) exit 1 ;;
esac
printf '%s\n' "$*" >> "$CMD_LOG"
exit 0
EOF
chmod +x "$work/bin/rmmod" "$work/bin/nmcli"

log=$work/cmd.log
: > "$log"

# $0 must be thunderbolt.sh: it sources _shared/common.sh from its own directory.
run() {
    # shellcheck disable=SC2016
    env THUNDERBOLT_SOURCE_ONLY=1 TB_ETCDIR="$work/etc" TB_SYS_CLASS_NET="$work/sysnet" \
        PATH="$work/bin:$PATH" CMD_LOG="$log" \
        sh -c '. "$0"; eval "$1"' "$root/scripts/thunderbolt.sh" "$1"
}

run '
ibverbs_configured() { return 0; }
net_active() { return 1; }
[ "$(toggle_target)" = net ]
ibverbs_configured() { return 1; }
net_active() { return 0; }
[ "$(toggle_target)" = ibverbs ]
ibverbs_configured() { return 1; }
net_active() { return 1; }
[ "$(toggle_target)" = off ]
load_net() { echo load_net >> "$CMD_LOG"; }
load_ibverbs() { echo load_ibverbs >> "$CMD_LOG"; }
release_ibverbs() { echo release_ibverbs >> "$CMD_LOG"; }
release_net() { echo release_net >> "$CMD_LOG"; }
: > "$CMD_LOG"
toggle
grep -qx release_ibverbs "$CMD_LOG"
grep -qx release_net "$CMD_LOG"
if grep -q '^load_' "$CMD_LOG"; then
    echo "off loaded a driver" >&2
    exit 1
fi
'

printf '%s\n' 'blacklist thunderbolt_net' > "$work/etc/modprobe.d/thunderbolt-ibverbs.conf"
printf '%s\n' thunderbolt_ibverbs > "$work/etc/modules-load.d/thunderbolt-ibverbs.conf"
printf '%s\n' unmanaged > "$work/etc/NetworkManager/conf.d/thunderbolt-ibverbs.conf"
: > "$log"
run '
module_loaded() { return 1; }
release_ibverbs
'
for f in \
    "$work/etc/modprobe.d/thunderbolt-ibverbs.conf" \
    "$work/etc/modules-load.d/thunderbolt-ibverbs.conf" \
    "$work/etc/NetworkManager/conf.d/thunderbolt-ibverbs.conf"
do
    if [ -e "$f" ]; then
        echo "release_ibverbs left $f" >&2
        exit 1
    fi
done
if [ -s "$log" ]; then
    echo "release_ibverbs called a driver command: $(cat "$log")" >&2
    exit 1
fi

printf '%s\n' unmanaged > "$work/etc/NetworkManager/conf.d/strixfold.conf"
: > "$log"
run '
net_module_loaded() { return 1; }
release_net
'
if [ -e "$work/etc/NetworkManager/conf.d/strixfold.conf" ]; then
    echo "release_net left strixfold.conf" >&2
    exit 1
fi
if [ -s "$log" ]; then
    echo "release_net called nmcli or rmmod while net was down: $(cat "$log")" >&2
    exit 1
fi

if grep -E 'amd_iommu=|update-grub|grub-install|grub-mkconfig' "$root/scripts/thunderbolt.sh"; then
    echo "thunderbolt.sh would change the kernel command line or GRUB" >&2
    exit 1
fi

echo "thunderbolt-toggle-stub: logic-tested (not a live switch)"
