#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
patch="$root/patches/rdna-boosts-v1.1.0.patch"
repo=https://github.com/ggml-org/llama.cpp.git
tag=v1.1.0
peel=171527522610996f5f0acf12334e185156ca8f44
tree="$SRC/llama.cpp"

if [ "$(id -u)" -ne 0 ]; then
    exec sudo --preserve-env=PREFIX,OPT,STATE "$0" "$@"
fi
install -d -m 0755 "$SRC"

if [ ! -d "$tree/.git" ]; then
    git clone --depth 1 --branch "$tag" "$repo" "$tree"
fi
git -C "$tree" remote set-url origin "$repo"
git -C "$tree" fetch --depth 1 origin tag "$tag"
git -C "$tree" checkout --detach FETCH_HEAD
got=$(git -C "$tree" rev-parse 'HEAD^{commit}')
[ "$got" = "$peel" ] || die "v1.1.0 peel is $got, want $peel"

[ -f "$patch" ] || die "patch not found: $patch"
if git -C "$tree" apply --reverse --check "$patch" >/dev/null 2>&1; then
    echo "patch already applied"
elif git -C "$tree" apply --check "$patch"; then
    git -C "$tree" apply "$patch"
else
    die "patch does not apply cleanly; not falling back to an unpatched tag"
fi

cmake_args="-DGGML_HIP=ON -DGPU_TARGETS=gfx1151 -DCMAKE_HIP_ARCHITECTURES=gfx1151 -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=${PREFIX}"
if grep -q 'GGML_VULKAN' "$tree/CMakeLists.txt" "$tree/ggml/CMakeLists.txt" 2>/dev/null; then
    cmake_args="$cmake_args -DGGML_VULKAN=ON"
fi
if grep -q 'GGML_RPC' "$tree/CMakeLists.txt" "$tree/ggml/CMakeLists.txt" 2>/dev/null; then
    cmake_args="$cmake_args -DGGML_RPC=ON"
fi

export HIPCXX="$(hipconfig -l)/clang"
export HIP_PATH="$(hipconfig -R)"
rm -rf "$tree/build"
# shellcheck disable=SC2086
cmake -S "$tree" -B "$tree/build" -G Ninja $cmake_args
cmake --build "$tree/build" -j "$(nproc)"
cmake --install "$tree/build"
echo "llama.cpp ${tag} installed to ${PREFIX}"
