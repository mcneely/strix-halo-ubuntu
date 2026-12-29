#!/bin/sh
# Install the AMD Gaia CLI from the latest GitHub release.
# The CLI package is gaia_<version>_amd64.deb (binary /usr/bin/gaia-cli).
# The gaia-agent-ui deb is a different program and is not accepted.
# Do not run gaia-cli: the first launch downloads into ~/.gaia.
set -eu
. "$(dirname "$0")/_shared/common.sh"

arch=$(dpkg --print-architecture)
[ "$arch" = "amd64" ] || die "gaia CLI deb is published for amd64 only (this host is $arch)"

need_root "$@"

url=$(gh_asset amd/gaia '^gaia_[^/]*_amd64\.deb$')
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
download "$url" "$work/gaia.deb"
pkg=$(dpkg-deb -f "$work/gaia.deb" Package)
[ "$pkg" = "gaia" ] || die "refusing package $pkg from $url; want the gaia CLI deb"
deb_readable "$work/gaia.deb"
DEBIAN_FRONTEND=noninteractive apt-get install -y "$work/gaia.deb"
dpkg -s gaia >/dev/null 2>&1 || die "package gaia is not installed"
[ -x /usr/bin/gaia-cli ] || die "/usr/bin/gaia-cli is missing after installing $url"
echo "gaia CLI installed from $url (not executed)"
