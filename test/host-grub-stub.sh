#!/bin/sh
# Logic test for scripts/host.sh set_grub_cmdline. Does not run update-grub
# or touch /etc/default/grub or /boot/grub/grub.cfg.
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin" "$work/boot"
cat > "$work/bin/update-grub" <<'EOF'
#!/bin/sh
if grep -q 'amdgpu.gttsize=126976' "$HOST_GRUB_DEFAULT"; then
    printf '%s\n' 'linux quiet amdgpu.gttsize=126976 ttm.pages_limit=32505856' > "$HOST_GRUB_CFG"
else
    printf '%s\n' 'linux quiet' > "$HOST_GRUB_CFG"
fi
EOF
cat > "$work/bin/update-grub-empty" <<'EOF'
#!/bin/sh
printf '%s\n' 'linux quiet' > "$HOST_GRUB_CFG"
EOF
chmod +x "$work/bin/update-grub" "$work/bin/update-grub-empty"

default=$work/default/grub
cfg=$work/boot/grub.cfg
mkdir -p "$work/default"
cat > "$default" <<'EOF'
GRUB_TIMEOUT=5
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
GRUB_CMDLINE_LINUX="quiet splash"
EOF

env HOST_SOURCE_ONLY=1 HOST_GRUB_DEFAULT="$default" HOST_GRUB_CFG="$cfg" PATH="$work/bin:$PATH" \
    sh -c '. "$0"; set_grub_cmdline' "$root/scripts/host.sh" > "$work/out"

got=$(grep '^GRUB_CMDLINE_LINUX_DEFAULT=' "$default")
want='GRUB_CMDLINE_LINUX_DEFAULT="quiet amdgpu.gttsize=126976 ttm.pages_limit=32505856"'
if [ "$got" != "$want" ]; then
    echo "cmdline is '$got'" >&2
    exit 1
fi
got_extras=$(grep '^GRUB_CMDLINE_LINUX=' "$default")
want_extras='GRUB_CMDLINE_LINUX="quiet splash processor.max_cstate=2 pcie_aspm=off"'
if [ "$got_extras" != "$want_extras" ]; then
    echo "extras is '$got_extras'" >&2
    exit 1
fi
if ! grep -q '^GRUB_TIMEOUT=5$' "$default"; then
    echo "other grub settings were changed" >&2
    cat "$default" >&2
    exit 1
fi
if grep -q amd_iommu "$default"; then
    echo "amd_iommu was set" >&2
    exit 1
fi
count=$(grep -c gttsize "$cfg")
if [ "$count" -le 0 ]; then
    echo "stub grub.cfg did not record gttsize" >&2
    exit 1
fi

# Second run must leave the appended tokens alone
env HOST_SOURCE_ONLY=1 HOST_GRUB_DEFAULT="$default" HOST_GRUB_CFG="$cfg" PATH="$work/bin:$PATH" \
    sh -c '. "$0"; set_grub_cmdline' "$root/scripts/host.sh" > /dev/null
got_again=$(grep '^GRUB_CMDLINE_LINUX=' "$default")
if [ "$got_again" != "$want_extras" ]; then
    echo "extras duplicated on re-run: '$got_again'" >&2
    exit 1
fi

cat > "$default" <<'EOF'
GRUB_TIMEOUT=0
EOF
mkdir -p "$work/emptybin"
cp "$work/bin/update-grub-empty" "$work/emptybin/update-grub"
chmod +x "$work/emptybin/update-grub"
if PATH="$work/emptybin:$PATH" env HOST_SOURCE_ONLY=1 HOST_GRUB_DEFAULT="$default" HOST_GRUB_CFG="$cfg" \
    sh -c '. "$0"; set_grub_cmdline' "$root/scripts/host.sh" 2>"$work/err"
then
    echo "a grub.cfg without gttsize should fail" >&2
    exit 1
fi
if ! grep -q gttsize "$work/err"; then
    echo "missing gttsize did not fail with that name" >&2
    cat "$work/err" >&2
    exit 1
fi

echo "host-grub-stub: logic-tested (update-grub was the stub, not the host)"
