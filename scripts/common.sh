#!/bin/sh
# Shared helpers. Sourced, not executed.
set -eu

PREFIX="${PREFIX:-/usr/local}"
OPT="${OPT:-/opt/strix-halo}"
STATE="${STATE:-/var/lib/strix-halo}"
SRC="${STATE}/src"
ROC_KEY_URL="${ROC_KEY_URL:-https://stable.repo.amd.com/rocm/gpg/packages.gpg}"
ROC_KEYRING="${ROC_KEYRING:-/etc/apt/keyrings/amdrocm.gpg}"
ROC_URI="${ROC_URI:-https://stable.repo.amd.com/rocm/core/packages/ubuntu2604/}"
VLLM_IMAGE="${VLLM_IMAGE:-rocm/vllm:rocm10.2.0_ubuntu24.04_py3.14-pytorch_2.14.0_vllm-0.32.0}"

die() {
    echo "error: $*" >&2
    exit 1
}

need_root() {
    if [ "$(id -u)" -ne 0 ]; then
        exec sudo -- "$0" "$@"
    fi
}

os_id() {
    . /etc/os-release
    printf '%s' "${ID:-}"
}

os_version() {
    . /etc/os-release
    printf '%s' "${VERSION_ID:-}"
}

require_ubuntu_2610() {
    [ "$(os_id)" = "ubuntu" ] || die "ID is $(os_id), want ubuntu"
    [ "$(os_version)" = "26.10" ] || die "VERSION_ID is $(os_version), want 26.10"
    variant=$(
        # shellcheck disable=SC1091
        . /etc/os-release
        printf '%s' "${VARIANT_ID:-}"
    )
    case "$variant" in
        server|"")
            echo "Ubuntu Server 26.10: device access is the render and video groups. There is no desktop seat ACL."
            ;;
        *)
            echo "warning: VARIANT_ID is ${variant}, not server. Continuing; device access is still the render and video groups."
            ;;
    esac
}

kernel_ok() {
    uname -r | python3 -c '
import re, sys
rel = sys.stdin.read().strip()
m = re.match(r"(\d+)\.(\d+)\.(\d+)-(\d+)", rel)
if not m:
    raise SystemExit("cannot parse kernel %s" % rel)
got = tuple(int(x) for x in m.groups())
if got < (7, 0, 0, 15):
    raise SystemExit("kernel %s is older than 7.0.0-15" % rel)
'
}

warn_flavour() {
    case "$(uname -r)" in
        *-oem*) ;;
        *) echo "warning: kernel flavour is not oem ($(uname -r))" ;;
    esac
}

print_pci() {
    found=0
    for dev in /sys/bus/pci/devices/*; do
        [ -f "$dev/vendor" ] || continue
        vendor=$(cat "$dev/vendor")
        device=$(cat "$dev/device")
        if [ "$vendor" = "0x1002" ] && [ "$device" = "0x1586" ]; then
            echo "PCI 1002:1586 present at ${dev##*/}"
            found=1
        fi
    done
    if [ "$found" -eq 0 ]; then
        echo "PCI 1002:1586 not present on this machine"
    fi
}

apt_install() {
    DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

gh_latest() {
    repo=$1
    curl -fsSL "https://api.github.com/repos/${repo}/releases/latest"
}

gh_asset() {
    # gh_asset owner/repo regex [prefer-substring] [tag]
    # tag is 'latest' (default) or a release tag, e.g. b1052-stable
    repo=$1
    pattern=$2
    prefer=${3:-}
    tag=${4:-latest}
    if [ "$tag" = "latest" ]; then
        gh_latest "$repo"
    else
        curl -fsSL "https://api.github.com/repos/${repo}/releases/tags/${tag}"
    fi | python3 -c '
import json, re, sys
data = json.load(sys.stdin)
pat = re.compile(sys.argv[1])
prefer = sys.argv[2]
assets = data.get("assets") or []
def pick(rows):
    if not rows:
        return None
    return rows[0]["browser_download_url"]
named = [a for a in assets if pat.search(a.get("name") or "")]
if prefer:
    hit = pick([a for a in named if prefer in a["name"]])
    if hit:
        print(hit)
        raise SystemExit(0)
generic = [a for a in named if "jammy" not in a["name"] and "noble" not in a["name"]]
hit = pick(generic) or pick(named)
if not hit:
    sys.stderr.write("no asset matched %s\n" % sys.argv[1])
    for a in assets:
        sys.stderr.write("  %s\n" % a.get("name"))
    raise SystemExit(1)
print(hit)
' "$pattern" "$prefer"
}

download() {
    url=$1
    dest=$2
    curl -fL --retry 3 -o "$dest" "$url"
}
