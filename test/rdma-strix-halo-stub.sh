#!/bin/sh
# Logic test for scripts/rdma.sh install_strix_halo. Does not run the installer.
# Evidence is the stub, not a live DKMS or SMU run.
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

log=$work/bash.log
mkdir -p "$work/bin" "$work/tree/tools"
cat > "$work/bin/bash" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$BASH_LOG"
exit "${BASH_RC:-0}"
EOF
chmod +x "$work/bin/bash"

script=$work/tree/tools/install-strix-halo.sh
printf '%s\n' '#!/bin/bash' 'exit 0' > "$script"

# $0 must be rdma.sh: it sources _shared/common.sh from its own directory.
run() {
    # shellcheck disable=SC2016
    env RDMA_SOURCE_ONLY=1 PATH="$work/bin:$PATH" BASH_LOG="$log" BASH_RC="${BASH_RC:-0}" \
        sh -c '. "$0"; install_strix_halo "$1"' "$root/scripts/rdma.sh" "$1"
}

run "$work/tree"
if ! grep -F "$script" "$log" >/dev/null; then
    echo "stub bash was not asked to run install-strix-halo.sh" >&2
    exit 1
fi
if grep -F -- '--no-h2h' "$log" >/dev/null || grep -F -- '--no-ringfix' "$log" >/dev/null; then
    echo "install-strix-halo.sh was passed a flag that turns a step off" >&2
    exit 1
fi
if [ "$(wc -l < "$log")" -ne 1 ]; then
    echo "expected one bash invocation, got:" >&2
    cat "$log" >&2
    exit 1
fi

if run "$work/missing" 2>"$work/err"; then
    echo "missing install-strix-halo.sh should fail" >&2
    exit 1
fi
if ! grep -F 'install-strix-halo.sh' "$work/err" >/dev/null; then
    echo "missing-script error did not name the file" >&2
    cat "$work/err" >&2
    exit 1
fi

: > "$log"
if BASH_RC=2 run "$work/tree" 2>"$work/err2"; then
    echo "a failing install-strix-halo.sh should fail the caller" >&2
    exit 1
fi

if grep -E 'amd_iommu=|update-grub|grub-install|grub-mkconfig' "$root/scripts/rdma.sh"; then
    echo "rdma.sh would change the kernel command line or GRUB" >&2
    exit 1
fi

make -C "$root" -n all > "$work/make-n"
if ! grep -F 'rdma.sh install' "$work/make-n" >/dev/null; then
    echo "make -n all does not run rdma.sh install" >&2
    exit 1
fi
if ! grep -F 'thunderbolt.sh net' "$work/make-n" >/dev/null; then
    echo "make -n all does not run thunderbolt.sh net" >&2
    exit 1
fi
if ! grep -F 'strixfold.sh setup' "$work/make-n" >/dev/null; then
    echo "make -n all does not run strixfold.sh setup" >&2
    exit 1
fi
if grep -F 'thunderbolt.sh ibverbs' "$work/make-n" >/dev/null; then
    echo "make -n all runs thunderbolt.sh ibverbs" >&2
    exit 1
fi
if grep -F 'thunderbolt.sh toggle' "$work/make-n" >/dev/null; then
    echo "make -n all runs thunderbolt.sh toggle" >&2
    exit 1
fi
if grep -F 'rdma.sh load-ibverbs' "$work/make-n" >/dev/null || grep -F 'strixfold.sh up' "$work/make-n" >/dev/null; then
    echo "make -n all still runs a moved thunderbolt routine" >&2
    exit 1
fi
last=$(awk 'NF && $0 !~ /^make: / { line = $0 } END { print line }' "$work/make-n")
case "$last" in
    *host.sh) ;;
    *)
        echo "make -n all does not end with host.sh: $last" >&2
        exit 1
        ;;
esac
host_at=$(awk '/host\.sh$/ { print NR; exit }' "$work/make-n")
rdma_at=$(awk '/rdma\.sh install$/ { print NR; exit }' "$work/make-n")
fold_at=$(awk '/strixfold\.sh setup$/ { print NR; exit }' "$work/make-n")
if [ -z "$host_at" ] || [ -z "$rdma_at" ] || [ -z "$fold_at" ]; then
    echo "make -n all is missing host, rdma, or strixfold" >&2
    exit 1
fi
if [ "$rdma_at" -ge "$host_at" ] || [ "$fold_at" -ge "$host_at" ]; then
    echo "host.sh is not after rdma and strixfold" >&2
    exit 1
fi

echo "rdma-strix-halo-stub: logic-tested (not a live install)"
