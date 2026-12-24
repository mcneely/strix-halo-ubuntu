#!/bin/bash
# Throwaway QEMU VM for the installer. Runs `make all` inside Ubuntu 26.10.
# Does not install host packages and does not change the host except the
# image cache (IMAGE_CACHE) and a temp overlay removed on exit.
#
# Exit codes: 0 guest reported PASS; 1 guest reported FAIL or no marker;
# 2 host environment problem (missing qemu/KVM/image).
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
IMAGE_URL=${IMAGE_URL:-https://cloud-images.ubuntu.com/releases/stonking/release/ubuntu-26.10-server-cloudimg-amd64.img}
SUMS_URL=${SUMS_URL:-https://cloud-images.ubuntu.com/releases/stonking/release/SHA256SUMS}
IMAGE_NAME=ubuntu-26.10-server-cloudimg-amd64.img
IMAGE_CACHE=${IMAGE_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/strix-halo-ubuntu/$IMAGE_NAME}
VM_SECONDS=${VM_SECONDS:-21600}
VM_MEM=${VM_MEM:-6G}
VM_CPUS=${VM_CPUS:-4}
VM_DISK=${VM_DISK:-64G}
GUEST_IP=10.0.2.2
PORT=${PORT:-18080}
UA=${UA:-Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0}

die() { echo "vm-harness: $*" >&2; exit 2; }

command -v qemu-system-x86_64 >/dev/null 2>&1 \
    || die "qemu-system-x86_64 not found. Run: make qemu-install"
command -v qemu-img >/dev/null 2>&1 \
    || die "qemu-img not found. Run: make qemu-install"
command -v xorriso >/dev/null 2>&1 || die "xorriso not found. Run: make qemu-install"
command -v curl >/dev/null 2>&1 || die "curl not found. Run: make qemu-install"
command -v python3 >/dev/null 2>&1 || die "python3 not found. Run: make qemu-install"
command -v timeout >/dev/null 2>&1 || die "timeout not found"
if [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
    die "/dev/kvm is not readable and writable by this user. KVM is required; this harness does not change host permissions"
fi

# An 8G guest on a 15G host filled swap and the host killed the test (SIGTERM)
# during the guest's update-initramfs. Keep 4G of MemAvailable for the host.
mem_to_bytes() {
    local spec=$1 n unit
    if [[ ! $spec =~ ^([0-9]+)([GgMmKk])?$ ]]; then
        die "VM_MEM must look like 4G or 512M (got $spec)"
    fi
    n=${BASH_REMATCH[1]}
    unit=${BASH_REMATCH[2]:-}
    case $unit in
        G|g) echo $((n * 1024 * 1024 * 1024)) ;;
        M|m) echo $((n * 1024 * 1024)) ;;
        K|k) echo $((n * 1024)) ;;
        *) echo "$n" ;;
    esac
}
avail_kb=$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo)
[ -n "$avail_kb" ] || die "MemAvailable missing from /proc/meminfo"
need_bytes=$(mem_to_bytes "$VM_MEM")
reserve_bytes=$((4 * 1024 * 1024 * 1024))
if (( need_bytes + reserve_bytes > avail_kb * 1024 )); then
    die "VM_MEM=$VM_MEM would leave under 4G MemAvailable (${avail_kb} kB). Lower VM_MEM."
fi

work=$(mktemp -d)
HTTP_PID=
cleanup() {
    if [ -n "${HTTP_PID:-}" ]; then
        kill "$HTTP_PID" 2>/dev/null || true
        wait "$HTTP_PID" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

image_ok() {
    local f=$1 magic sums want got
    magic=$(od -An -tx1 -N 4 "$f" | tr -d ' \n')
    [ "$magic" = "514649fb" ] || return 1
    sums=$(mktemp)
    curl -fsSL --retry 3 -A "$UA" -o "$sums" "$SUMS_URL" || { rm -f "$sums"; return 1; }
    want=$(awk -v n="$IMAGE_NAME" '$2 == ("*" n) { print $1; exit }' "$sums")
    rm -f "$sums"
    [ -n "$want" ] || return 1
    got=$(sha256sum "$f" | awk '{print $1}')
    [ "$got" = "$want" ]
}

mkdir -p "$(dirname "$IMAGE_CACHE")"
if [ -f "$IMAGE_CACHE" ] && image_ok "$IMAGE_CACHE"; then
    echo "vm-harness: using cached image $IMAGE_CACHE"
else
    echo "vm-harness: downloading $IMAGE_URL"
    curl -fSL --retry 3 -A "$UA" -o "$IMAGE_CACHE.partial" "$IMAGE_URL" \
        || die "download failed: $IMAGE_URL"
    if ! image_ok "$IMAGE_CACHE.partial"; then
        rm -f "$IMAGE_CACHE.partial"
        die "downloaded image failed qcow2 magic or SHA256SUMS check"
    fi
    mv "$IMAGE_CACHE.partial" "$IMAGE_CACHE"
fi

qemu-img create -f qcow2 -b "$IMAGE_CACHE" -F qcow2 "$work/overlay.qcow2" "$VM_DISK" >/dev/null

# Allow-list only. The guest must not receive editor state, caches, or scratch.
tar -C "$ROOT" -cf "$work/repo.tar" \
    Makefile setup.sh AGENTS.md README.md \
    scripts patches docs test

python3 -m http.server "$PORT" -b 0.0.0.0 -d "$work" >"$work/http.log" 2>&1 &
HTTP_PID=$!
ok=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if curl -fsS -o /dev/null --max-time 1 "http://127.0.0.1:${PORT}/repo.tar"; then
        ok=1
        break
    fi
    sleep 0.2
done
if [ "$ok" != 1 ]; then
    echo "vm-harness: http log:" >&2
    cat "$work/http.log" >&2 || true
    die "repo HTTP server did not come up on port $PORT"
fi

seed_dir="$work/seed"
mkdir -p "$seed_dir"
sed "s|@REPO_URL@|http://${GUEST_IP}:${PORT}|g" "$ROOT/test/guest-init.sh" > "$seed_dir/user-data"
cat > "$seed_dir/meta-data" <<'EOF'
instance-id: strix-halo-test
local-hostname: strix-halo-test
EOF
( cd "$seed_dir" && xorriso -as mkisofs -r -J -V cidata -o "$work/seed.iso" \
    -no-pad user-data meta-data >/dev/null )

echo "vm-harness: booting Ubuntu 26.10 guest (${VM_SECONDS}s max, ${VM_MEM} RAM, ${VM_CPUS} cpus, disk ${VM_DISK})"
set +e
timeout --foreground "$VM_SECONDS" qemu-system-x86_64 \
    -name strix-halo-test \
    -m "$VM_MEM" \
    -smp "$VM_CPUS" \
    -nographic \
    -serial mon:stdio \
    -machine q35,accel=kvm \
    -cpu host \
    -no-reboot \
    -drive "file=$work/overlay.qcow2,if=virtio,format=qcow2" \
    -drive "file=$work/seed.iso,if=virtio,format=raw,readonly=on" \
    -netdev user,id=n0 \
    -device virtio-net-pci,netdev=n0 \
    2>&1 | tee "$work/serial.log"
rc=$?
set -e
if [ "$rc" = "124" ]; then
    echo "vm-harness: VM timed out after ${VM_SECONDS}s" >&2
fi
marker=$(grep -E '^GUEST-RESULT: ' "$work/serial.log" | tail -1 || true)
if [ -z "$marker" ]; then
    echo "vm-harness: FAIL - guest did not report GUEST-RESULT" >&2
    exit 1
fi
echo "vm-harness: $marker"
case "$marker" in
    "GUEST-RESULT: PASS") exit 0 ;;
    *) exit 1 ;;
esac
