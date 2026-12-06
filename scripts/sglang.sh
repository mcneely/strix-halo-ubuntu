#!/bin/sh
# Strix Halo path from https://docs.sglang.io/docs/hardware-platforms/amd_gpu
# gfx1151 is not the Instinct rocm.Dockerfile. Do not pull lmsysorg/sglang.
# Do not edit GRUB. Do not set SGLANG_USE_AITER=1.
set -eu
. "$(dirname "$0")/common.sh"

if [ "$(id -u)" -ne 0 ]; then
    exec sudo --preserve-env=PREFIX,OPT,STATE "$0" "$@"
fi

if ! command -v docker >/dev/null 2>&1; then
    apt-get update
    apt_install docker.io docker-cli docker-buildx docker-compose-v2
fi
if getent group docker >/dev/null && [ "${SUDO_USER:-root}" != "root" ]; then
    usermod -aG docker "$SUDO_USER"
fi

image=$(curl -fsSL "https://hub.docker.com/v2/repositories/rocm/sgl-dev/tags?page_size=100&name=gfx1151" \
    | python3 -c '
import json, sys
data = json.load(sys.stdin)
rows = []
for row in data.get("results") or []:
    name = row.get("name") or ""
    if "gfx1151" not in name or name in ("latest", "nightly"):
        continue
    rows.append((row.get("last_updated") or "", name))
if not rows:
    raise SystemExit("no rocm/sgl-dev tag matched gfx1151")
rows.sort()
print("rocm/sgl-dev:" + rows[-1][1])
')
case "$image" in
    rocm/sgl-dev:*gfx1151*) ;;
    *) die "refusing image $image" ;;
esac

docker pull "$image"
install -d -m 0755 "$STATE" "$PREFIX/bin"
printf '%s\n' "$image" > "$STATE/sglang-image"

cat > "$PREFIX/bin/sglang-run" <<'EOF'
#!/bin/sh
set -eu
image=$(cat /var/lib/strix-halo/sglang-image)
case "$image" in
    rocm/sgl-dev:*gfx1151*) ;;
    *)
        echo "refusing image $image" >&2
        exit 1
        ;;
esac
if [ "$#" -eq 0 ]; then
    echo "gfx1151 defaults: --attention-backend triton --num-gpus 1; SGLANG_USE_AITER=0" >&2
    set -- bash
fi
exec docker run -it --rm \
    --device=/dev/kfd \
    --device=/dev/dri \
    --group-add video \
    --group-add render \
    --security-opt seccomp=unconfined \
    --ipc=host \
    --shm-size 16g \
    -p 30000:30000 \
    -v "${HOME}/.cache/huggingface:/root/.cache/huggingface" \
    -e SGLANG_USE_AITER=0 \
    "$image" "$@"
EOF
chmod 0755 "$PREFIX/bin/sglang-run"
echo "sglang image $image"
