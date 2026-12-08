#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"

repo=https://github.com/ggml-org/llama.cpp.git
fork_repo=https://github.com/stew675/llama-cpp-rdna-boosts.git
tag=v18-81a22ceb7-r442
base=81a22ceb7bf3026860664cc08d8918849c7ad65d
peel_want=62f12e6078e427f8493792ab99d347c786ec75e2
tree_want=8c3e722fa3b52c6e08f4790977624210de7faf90
tree="$SRC/llama.cpp"
fork_cache="$SRC/forks/rdna-boosts"

if [ "$(id -u)" -ne 0 ]; then
    exec sudo --preserve-env=PREFIX,OPT,STATE "$0" "$@"
fi
install -d -m 0755 "$SRC" "$fork_cache"

# Scope git safe.directory to the build tree and the fork cache only.
for d in "$tree" "$fork_cache"; do
    if [ -d "$d/.git" ]; then
        git -C "$d" config --local --get safe.directory >/dev/null 2>&1 \
            || git -C "$d" config --local --add safe.directory "$d"
    fi
done

# 1. Fetch the base commit (not a tag) and force the build tree back to it.
mkdir -p "$tree"
if [ ! -d "$tree/.git" ]; then
    git -C "$tree" init
fi
if ! git -C "$tree" remote get-url origin >/dev/null 2>&1; then
    git -C "$tree" remote add origin "$repo"
fi
git -C "$tree" remote set-url origin "$repo"
git -C "$tree" fetch --depth 1 origin "$base"
git -C "$tree" checkout --detach FETCH_HEAD
git -C "$tree" reset --hard "$base"

# 2. Fetch the fork tag into the cache under $SRC; verify peel and release.json.
if [ ! -d "$fork_cache/.git" ]; then
    git -C "$fork_cache" init
fi
if ! git -C "$fork_cache" remote get-url origin >/dev/null 2>&1; then
    git -C "$fork_cache" remote add origin "$fork_repo"
fi
git -C "$fork_cache" remote set-url origin "$fork_repo"
git -C "$fork_cache" fetch --depth 1 origin tag "$tag"
got=$(git -C "$fork_cache" rev-parse "$tag^{commit}")
[ "$got" = "$peel_want" ] || die "${tag} peel is $got, want $peel_want"

release_json=$(git -C "$fork_cache" show "refs/tags/$tag:release.json")
RELEASE_JSON="$release_json" BASE="$base" TREE_WANT="$tree_want" python3 -c '
import json, os, sys
data = json.loads(os.environ["RELEASE_JSON"])
base = data.get("base", "")
got_tree = data.get("tree", "")
if not os.environ["BASE"].startswith(base) and not base.startswith(os.environ["BASE"]):
    sys.stderr.write("release.json base %s disagrees with pinned %s\n" % (base, os.environ["BASE"]))
    sys.exit(1)
if got_tree != os.environ["TREE_WANT"]:
    sys.stderr.write("release.json tree %s disagrees with pinned %s\n" % (got_tree, os.environ["TREE_WANT"]))
    sys.exit(1)
' || die "release.json does not match the pins recorded in PLAN.md"

# Materialise the patches/ directory from the tag (never touch research/).
rm -rf "$fork_cache/patches"
git -C "$fork_cache" archive "refs/tags/$tag" patches/ | tar -x -C "$fork_cache"

# Default series: 00*.patch then 03*.patch, in sorted order, exactly 20 files.
p00=$(ls "$fork_cache/patches"/00*.patch 2>/dev/null | sort)
p03=$(ls "$fork_cache/patches"/03*.patch 2>/dev/null | sort)
count=$( { echo "$p00"; echo "$p03"; } | grep -c . )
[ "$count" -eq 20 ] || die "default series has $count patches, want 20 (PLAN.md)"
for f in $p00 $p03; do
    case "$f" in
        */00*.patch|*/03*.patch) ;;
        *) die "unexpected patch file in default series: $f" ;;
    esac
done

# Ensure a local commit identity exists on the build tree only if missing.
if ! git -C "$tree" config --get user.email >/dev/null 2>&1; then
    git -C "$tree" config --local user.name "rdna-boosts installer"
    git -C "$tree" config --local user.email "rdna-boosts@localhost"
fi

# 3. git am the default series; abort and die on any failure or wrong tree.
am_running=0
for p in $p00 $p03; do
    if ! git -C "$tree" am "$p"; then
        am_running=1
        git -C "$tree" am --abort 2>/dev/null || true
        die "git am failed on $p; build aborted"
    fi
done

got_tree=$(git -C "$tree" rev-parse 'HEAD^{tree}')
if [ "$got_tree" != "$tree_want" ]; then
    git -C "$tree" am --abort 2>/dev/null || true
    die "applied tree is $got_tree, want $tree_want"
fi

# 4. Build and install.
# Vulkan is enabled only when the shader toolchain is actually findable; the option
# string existing in cmake files does not mean the package is present.
cmake_args="-DGGML_HIP=ON -DGPU_TARGETS=gfx1151 -DCMAKE_HIP_ARCHITECTURES=gfx1151 -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=${PREFIX}"
if grep -q 'GGML_VULKAN' "$tree/CMakeLists.txt" "$tree/ggml/CMakeLists.txt" 2>/dev/null; then
    if ! find /usr/share/cmake /usr/lib/cmake /usr/lib/x86_64-linux-gnu/cmake \
        \( -name 'SPIRV-HeadersConfig.cmake' -o -name 'spirv-headers-config.cmake' \) 2>/dev/null | grep -q .; then
        apt-get update
        apt_install spirv-headers
    fi
    if ! command -v glslangValidator >/dev/null 2>&1 && ! command -v glslc >/dev/null 2>&1; then
        apt_install glslang-tools
    fi
    vulkan_ok=0
    if find /usr/share/cmake /usr/lib/cmake /usr/lib/x86_64-linux-gnu/cmake \
        \( -name 'SPIRV-HeadersConfig.cmake' -o -name 'spirv-headers-config.cmake' \) 2>/dev/null | grep -q . \
        && { command -v glslangValidator >/dev/null 2>&1 || command -v glslc >/dev/null 2>&1; }; then
        vulkan_ok=1
    fi
    if [ "$vulkan_ok" -eq 1 ]; then
        cmake_args="$cmake_args -DGGML_VULKAN=ON"
    else
        echo "warning: SPIRV-Headers config or a shader compiler (glslangValidator/glslc) not found after installing spirv-headers + glslang-tools; building with GGML_VULKAN=OFF"
        cmake_args="$cmake_args -DGGML_VULKAN=OFF"
    fi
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
