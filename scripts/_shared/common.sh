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

# cloud-init leaves HOME unset. Git then exits 128: fatal: $HOME not set.
if [ -z "${HOME:-}" ]; then
    HOME=$(getent passwd "$(id -un)" | cut -d: -f6)
    if [ -z "$HOME" ]; then
        if [ "$(id -u)" -eq 0 ]; then
            HOME=/root
        else
            echo "error: HOME is unset and $(id -un) has no passwd home" >&2
            exit 1
        fi
    fi
    export HOME
fi

# A gfx1151 device link is killed when several run at once. Count jobs from
# total RAM, 4G each, not from MemAvailable (that drops once the link starts).
build_jobs() {
    local total_kb jobs n
    total_kb=$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo)
    jobs=1
    if [ -n "$total_kb" ]; then
        jobs=$((total_kb / 1024 / 4096))
        if [ "$jobs" -lt 1 ]; then
            jobs=1
        fi
    fi
    n=$(nproc 2>/dev/null || echo 1)
    if [ "$jobs" -gt "$n" ]; then
        jobs=$n
    fi
    printf '%s\n' "$jobs"
}

# One device link still needs more RAM than a 6G guest has. Swap is on disk.
ensure_build_swap() {
    local total_kb swapfile
    total_kb=$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo)
    if [ -n "$total_kb" ] && [ "$total_kb" -ge $((12 * 1024 * 1024)) ]; then
        return 0
    fi
    if swapon --show 2>/dev/null | grep -q .; then
        return 0
    fi
    swapfile=$STATE/build.swap
    install -d -m 0755 "$STATE"
    if [ ! -f "$swapfile" ]; then
        if ! fallocate -l 8G "$swapfile" 2>/dev/null; then
            dd if=/dev/zero of="$swapfile" bs=1M count=8192 status=none
        fi
        chmod 600 "$swapfile"
        mkswap "$swapfile" >/dev/null
    fi
    swapon "$swapfile"
    echo "build swap on $swapfile"
}

die() {
    echo "error: $*" >&2
    exit 1
}

need_root() {
    if [ "$(id -u)" -ne 0 ]; then
        exec sudo --preserve-env=PREFIX,OPT,STATE,VLLM_IMAGE,HSA_OVERRIDE_GFX_VERSION,ROC_KEY_URL,ROC_KEYRING,ROC_URI,GH_TOKEN,GITHUB_TOKEN,STRIX_NODE,TBV_ADDR "$0" "$@"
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

# mktemp dirs are mode 700, so apt's _apt user cannot read a deb stored there
# and falls back to an unsandboxed root download.
deb_readable() {
    local deb dir
    for deb in "$@"; do
        [ -f "$deb" ] || die "deb not found: $deb"
        dir=$(dirname "$deb")
        chmod a+rx "$dir"
        chmod a+r "$deb"
    done
}

gh_api() {
    # gh_api <url>
    # Fetch <url> and print the response body to stdout.
    # Dies with a clear alert (rate limit / other non-2xx / unreachable) otherwise,
    # so a caller never feeds an error page to a JSON parser.
    url=$1
    tmp=$(mktemp)
    hdr=$(mktemp)
    set -- -sS -L -D "$hdr" -o "$tmp" -w '%{http_code}' \
        --connect-timeout 15 --max-time 60 \
        -H 'Accept: application/vnd.github+json' \
        -H 'User-Agent: Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/156.0.0.0 Mobile Safari/537.36'
    if [ -n "${GH_TOKEN:-}" ]; then
        set -- "$@" -H "Authorization: Bearer $GH_TOKEN"
    elif [ -n "${GITHUB_TOKEN:-}" ]; then
        set -- "$@" -H "Authorization: Bearer $GITHUB_TOKEN"
    fi
    code=$(curl "$@" "$url") || code=${code:-000}
    rate_limited=0
    if [ "$code" = "429" ]; then
        rate_limited=1
    elif [ "$code" = "403" ]; then
        if grep -qi 'rate limit' "$tmp" || grep -qi 'rate limit' "$hdr"; then
            rate_limited=1
        fi
        remaining=$(grep -i '^X-RateLimit-Remaining:' "$hdr" | head -1 | tr -d '\r' | awk '{print $2}')
        if [ "$remaining" = "0" ]; then
            rate_limited=1
        fi
    fi
    if [ "$rate_limited" -eq 1 ]; then
        reset=$(grep -i '^X-RateLimit-Reset:' "$hdr" | head -1 | tr -d '\r' | awk '{print $2}')
        msg="GitHub API rate limit exceeded (HTTP $code) for $url — unauthenticated GitHub API calls are capped at 60 requests/hour. Wait and retry, or export GH_TOKEN or GITHUB_TOKEN."
        if [ -n "$reset" ]; then
            ts=$(date -d "@$reset" '+%Y-%m-%d %H:%M:%S %z' 2>/dev/null)
            if [ -n "$ts" ]; then
                msg="$msg Resets at $ts."
            fi
        fi
        rm -f "$tmp" "$hdr"
        die "$msg"
    fi
    case "$code" in
        2*) ;;
        *)
            snippet=$(tr -d '\n' < "$tmp" | head -c 200)
            rm -f "$tmp" "$hdr"
            if [ -n "$snippet" ]; then
                die "GitHub API returned HTTP $code for $url: $snippet"
            fi
            die "GitHub API returned HTTP $code for $url"
            ;;
    esac
    cat "$tmp"
    rm -f "$tmp" "$hdr"
}

gh_latest() {
    repo=$1
    gh_api "https://api.github.com/repos/${repo}/releases/latest"
}

gh_asset() {
    # gh_asset owner/repo regex [prefer-substring] [tag]
    # tag is 'latest' (default) or a release tag, e.g. b1052-stable
    repo=$1
    pattern=$2
    prefer=${3:-}
    tag=${4:-latest}
    if [ "$tag" = "latest" ]; then
        body=$(mktemp)
        gh_api "https://api.github.com/repos/${repo}/releases/latest" > "$body"
    else
        body=$(mktemp)
        gh_api "https://api.github.com/repos/${repo}/releases/tags/${tag}" > "$body"
    fi
    python3 -c '
import json, re, sys
data = None
try:
    data = json.load(open(sys.argv[3]))
except Exception as e:
    sys.stderr.write("error: could not parse GitHub API response (%s)\n" % e)
    raise SystemExit(1)
if not isinstance(data, dict):
    sys.stderr.write("error: GitHub API response is not a JSON object\\n")
    raise SystemExit(1)
pat = re.compile(sys.argv[1])
prefer = sys.argv[2]
assets = data.get("assets") or []
if not assets and "rate limit" in str(data.get("message") or "").lower():
    sys.stderr.write("error: GitHub API rate limit exceeded — unauthenticated GitHub API calls are capped at 60 requests/hour. Wait and retry, or export GH_TOKEN or GITHUB_TOKEN.\\n")
    raise SystemExit(1)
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
    sys.stderr.write("no asset matched %s\\n" % sys.argv[1])
    for a in assets:
        sys.stderr.write("  %s\\n" % a.get("name"))
    raise SystemExit(1)
print(hit)
' "$pattern" "$prefer" "$body"
    status=$?
    rm -f "$body"
    return "$status"
}

download() {
    url=$1
    dest=$2
    curl -fL --retry 3 -o "$dest" "$url"
}

# set_env <file> <key> <value> — idempotently set KEY=VALUE in <file>.
# Replaces an existing KEY= line in place; otherwise appends.
set_env() {
    local file=$1 key=$2 val=$3
    if grep -q "^${key}=" "$file"; then
        sed -i "s|^${key}=.*|${key}=${val}|" "$file"
    else
        printf '%s=%s\n' "$key" "$val" >> "$file"
    fi
}
