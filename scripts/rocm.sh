#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"
require_ubuntu_2610

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
fi

install -d -m 0755 /etc/apt/keyrings /etc/apt/sources.list.d
tmp=$(mktemp)
download "$ROC_KEY_URL" "$tmp"
gpg --dearmor < "$tmp" > /tmp/amdrocm.gpg
rm -f "$tmp"
install -m 0644 /tmp/amdrocm.gpg "$ROC_KEYRING"
rm -f /tmp/amdrocm.gpg

cat > /etc/apt/sources.list.d/amdrocm-stable.sources <<EOF
X-Repo-Id: amdrocm-stable
Types: deb
URIs: ${ROC_URI}
Suites: stable
Components: main
Architectures: amd64
Signed-By: ${ROC_KEYRING}
Enabled: yes
EOF
echo "AMD has no ubuntu2610 package index. Using ${ROC_URI}."

installed=$(dpkg-query -W -f '${Package}\n' 2>/dev/null || true)
remove=""
for pkg in $installed; do
    case "$pkg" in
        rocm|rocm-dev|hipcc|libamdhip64-*)
            remove="$remove $pkg"
            ;;
    esac
done
if [ -n "$remove" ]; then
    # shellcheck disable=SC2086
    apt-get remove -y $remove
fi

apt-get update
apt-cache show amdrocm10.2-gfx1151 >/dev/null 2>&1 \
    || die "amdrocm10.2-gfx1151 is not in ${ROC_URI}"
apt_install amdrocm10.2 amdrocm10.2-gfx1151

dev=$(apt-cache search --names-only '^amdrocm' \
    | awk '{print $1}' \
    | awk '/10\.2/ && /gfx1151/ && /(dev|sdk)/ && $0 != "amdrocm10.2" && $0 != "amdrocm10.2-gfx1151" {print; exit}')
if [ -z "$dev" ]; then
    apt-cache search --names-only '^amdrocm' >&2 || true
    die "no ROCm 10.2 gfx1151 developer package in the AMD repo"
fi
echo "installing developer package $dev"
apt_install "$dev"

if [ -n "${HSA_OVERRIDE_GFX_VERSION:-}" ]; then
    die "HSA_OVERRIDE_GFX_VERSION is set; unset it"
fi
echo "rocm packages installed. After reboot, rocminfo should list gfx1151 and hipconfig should be 7.17.x."
