#!/bin/sh
# Install Gufo.
# The APT repository is Debian 13 (trixie) and Debian 14 (forky) only.
# Ubuntu uses the Linux archive, then a source build of that same release tag.
set -eu
. "$(dirname "$0")/_shared/common.sh"

need_root "$@"

json=$(mktemp)
work=
cleanup() {
    rm -f "$json"
    if [ -n "${work:-}" ]; then
        rm -rf "$work"
    fi
}
trap cleanup EXIT
gh_latest gufo-org/gufo > "$json"
tag=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tag_name"])' "$json")
[ -n "$tag" ] || die "gufo latest release has no tag_name"

os_name=$(os_id)
os_ver=$(os_version)
if [ "$os_name" = "debian" ]; then
    suite=""
    case "$os_ver" in
        13) suite=trixie ;;
        14) suite=forky ;;
    esac
    if [ -n "$suite" ]; then
        echo "installing gufo from the Debian APT repo (suite $suite)"
        curl -fsSLo /tmp/gufo-keyring.deb https://apt.gufo.blog/gufo-archive-keyring.deb
        deb_readable /tmp/gufo-keyring.deb
        apt-get install -y /tmp/gufo-keyring.deb
        rm -f /tmp/gufo-keyring.deb
        if [ "$suite" = "forky" ]; then
            sed -i 's/^Suites: .*/Suites: forky/' /etc/apt/sources.list.d/gufo.sources
        fi
        apt-get update
        apt-get install -y gufo
        echo "gufo installed (APT, $suite)."
        exit 0
    fi
fi

echo "not using the Gufo APT repo on ${os_name} ${os_ver}; it publishes trixie and forky only"

url=$(python3 -c '
import json, re, sys
data = json.load(open(sys.argv[1]))
hit = None
for a in data.get("assets") or []:
    name = a.get("name") or ""
    if re.search(r"^gufo-v.+-linux-x86_64\.tar\.gz$", name):
        hit = a.get("browser_download_url")
        break
if not hit:
    raise SystemExit(1)
print(hit)
' "$json") || url=""

archive_ok=0
if [ "$(uname -m)" = "x86_64" ] && [ -n "$url" ]; then
    work=$(mktemp -d)
    base=$(basename "$url")
    echo "downloading gufo archive $url"
    if download "$url" "$work/$base" && download "${url}.sha256" "$work/${base}.sha256"; then
        if (cd "$work" && sha256sum --check "${base}.sha256"); then
            rm -rf "$OPT/gufo"
            install -d -m 0755 "$OPT/gufo"
            tar -C "$OPT/gufo" -xzf "$work/$base"
            launcher=$(find "$OPT/gufo" -type f -path '*/bin/gufo' | head -1)
            [ -n "$launcher" ] || die "extracted archive has no bin/gufo"
            chmod +x "$launcher"
            ln -sfn "$launcher" "$PREFIX/bin/gufo"
            archive_ok=1
        else
            echo "warning: gufo archive checksum failed; trying a source build of $tag" >&2
        fi
    else
        echo "warning: gufo archive download failed; trying a source build of $tag" >&2
    fi
fi

if [ "$archive_ok" -eq 1 ]; then
    echo "gufo installed (archive) at $OPT/gufo"
    exit 0
fi

if [ -n "${work:-}" ]; then
    rm -rf "$work"
    work=
fi
echo "building gufo $tag from source"
work=$(mktemp -d)
clone_dir=$work/gufo
git clone --depth 1 --branch "$tag" https://github.com/gufo-org/gufo.git "$clone_dir"
apt-get update
apt_install build-essential cmake ninja-build pkg-config \
    libicu-dev libssl-dev libwebp-dev libopus-dev uuid-dev \
    libavformat-dev libavcodec-dev libavutil-dev libswscale-dev ffmpeg \
    libhipblas-dev libhipblaslt-dev librocblas-dev \
    libhipcub-dev librocprim-dev librocwmma-dev git
(
    cd "$clone_dir"
    cmake --preset release -DCMAKE_INSTALL_PREFIX="$PREFIX"
    jobs=$(build_jobs)
    if [ "$jobs" -gt 4 ]; then
        jobs=4
    fi
    echo "building gufo with $jobs jobs"
    cmake --build --preset release --parallel "$jobs"
    cmake --install build/release --strip
)
echo "gufo installed (source, $tag)"
