#!/bin/sh
set -eu
. "$(dirname "$0")/_shared/common.sh"

cmd=${1:?usage: vendors.sh strata|unsloth|mlx|vllm|lmstudio|lemonade}

need_root "$@"
install -d -m 0755 "$OPT" "$PREFIX/bin"

case "$cmd" in
strata)
    # Official installer (upstream one-line), pointed at the system layout.
    # The engine is fetched by `strata launch` later from the signed feed.
    install_sh=$(mktemp)
    curl -fsSL --connect-timeout 15 --max-time 120 \
        "https://github.com/Niko1221/Strata/releases/latest/download/install.sh" \
        -o "$install_sh"
    rm -rf "$OPT/strata"
    STRATA_DATA_DIR="$OPT/strata" STRATA_BIN_DIR="$PREFIX/bin" sh "$install_sh"
    rm -f "$install_sh"
    chmod -R a+rX "$OPT/strata"
    if [ -n "${SUDO_USER:-}" ]; then
        sudo -u "$SUDO_USER" "$PREFIX/bin/strata" --version
    else
        "$PREFIX/bin/strata" --version
    fi
    echo "strata installed at $OPT/strata"
    ;;
unsloth)
    url=$(gh_asset unslothai/unsloth 'Unsloth-Desktop-Ubuntu\.deb$')
    work=$(mktemp -d)
    download "$url" "$work/unsloth.deb"
    deb_readable "$work/unsloth.deb"
    apt-get install -y "$work/unsloth.deb"
    rm -rf "$work"
    ;;
mlx)
    # Pin b1052-stable: latest (b1053) ships macOS-only. The Linux ROCm build lives on this tag.
    url=$(gh_asset lemonade-sdk/lemon-mlx-engine 'ubuntu-rocm-x64' '' b1052-stable) \
        || die "no Linux ubuntu/rocm x64 build in lemonade-sdk/lemon-mlx-engine at b1052-stable"
    work=$(mktemp -d)
    download "$url" "$work/mlx.zip"
    rm -rf "$OPT/mlx"
    install -d -m 0755 "$OPT/mlx"
    python3 -m zipfile -e "$work/mlx.zip" "$OPT/mlx"
    rm -rf "$work"
    ;;
vllm)
    apt-get update
    apt_install docker.io docker-cli docker-buildx docker-compose-v2
    if getent group docker >/dev/null && [ "${SUDO_USER:-root}" != "root" ]; then
        usermod -aG docker "$SUDO_USER"
    fi
    docker pull "$VLLM_IMAGE"
    cat > "$PREFIX/bin/vllm-run" <<EOF
#!/bin/sh
exec docker run --rm \\
    --device=/dev/kfd \\
    --device=/dev/dri \\
    --group-add video \\
    --group-add render \\
    ${VLLM_IMAGE} "\$@"
EOF
    chmod 0755 "$PREFIX/bin/vllm-run"
    ;;
lmstudio)
    work=$(mktemp -d)
    download "https://lmstudio.ai/install.sh" "$work/install.sh"
    if ! bash "$work/install.sh" --no-modify-path </dev/null; then
        echo "https://lmstudio.ai/download" >&2
        exit 1
    fi
    rm -rf "$work"
    ;;
lemonade)
    json=$(mktemp)
    gh_latest lemonade-sdk/lemonade > "$json"
    ppa=$(python3 -c '
import json, re, sys
try:
    data = json.load(open(sys.argv[1]))
except Exception as e:
    sys.stderr.write("error: could not parse GitHub API response (%s) — GitHub API rate limit exceeded. Unauthenticated GitHub API calls are capped at 60 requests/hour. Wait and retry, or export GH_TOKEN or GITHUB_TOKEN.\n" % e)
    raise SystemExit(1)
body = data.get("body") or ""
m = re.search(r"ppa:[A-Za-z0-9_./+-]+", body)
if m:
    print(m.group(0))
' "$json")
    if [ -n "$ppa" ]; then
        apt-get update
        apt_install software-properties-common
        add-apt-repository -y "$ppa"
        apt-get update
        apt_install lemonade-server || apt_install lemonade
        rm -f "$json"
        exit 0
    fi
    url=$(python3 -c '
import json, re, sys
data = json.load(open(sys.argv[1]))
for a in data.get("assets") or []:
    name = a.get("name") or ""
    if re.search(r"ubuntu", name, re.I) and re.search(r"\.(tar\.gz|deb)$", name):
        print(a["browser_download_url"])
        raise SystemExit(0)
raise SystemExit(1)
' "$json" || true)
    if [ -z "$url" ]; then
        python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("html_url",""))' "$json" >&2
        die "lemonade release has no PPA and no Ubuntu tarball"
    fi
    work=$(mktemp -d)
    download "$url" "$work/lemonade.asset"
    case "$url" in
        *.deb)
            deb_readable "$work/lemonade.asset"
            apt-get install -y "$work/lemonade.asset"
            ;;
        *)
            install -d -m 0755 "$OPT/lemonade"
            tar -C "$OPT/lemonade" -xzf "$work/lemonade.asset"
            ;;
    esac
    rm -rf "$work" "$json"
    ;;
*)
    die "unknown vendor: $cmd"
    ;;
esac
