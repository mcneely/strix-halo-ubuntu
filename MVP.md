# Ubuntu Server 26.10 Strix Halo installer plan

Retarget the Makefile from Debian 12/13 to Ubuntu Server 26.10 for a Ryzen AI MAX+ 395 with Radeon 8060S (PCI `1002:1586`, ISA `gfx1151`). Three deliverables: the Makefile, a shell script that clones this repo from GitHub and runs Makefile targets, and a `docker-compose.yml` that tests the installation.

Out of scope: TensorFold/StrixFold, Dwarfstar/DS4, Nix, Darwin, and reading the development machine's hardware.

## Rule

Use a distro or vendor package when that package provides the function the target needs. Compile only when no such package exists, or the package is the wrong version or is missing a required backend. Do not install two ROCm stacks. Ubuntu's archive ROCm and AMD's `amdrocm10.2` packages coexist instead of upgrading each other, and two `hipconfig` outputs will break later builds.[6]

`gfx1151` is RDNA 3.5, not RDNA 4.5. RDNA 4 is `gfx1200`/`gfx1201`. Every GPU flag in this plan is `gfx1151`.[19]

## Decided

AMD ROCm 10.2 with the HIP 7.17 that ships in that release. Do not install Ubuntu `rocm`, `rocm-dev`, `hipcc`, or `python3-torch-rocm`. One stack only. If any of those archive packages are already installed, remove them before the AMD packages so `hipconfig` cannot point at 7.1.[6][11][12]

PyTorch, when a target needs it, comes from an AMD wheel built for this ROCm, not from the Ubuntu 2.9.1 package. That package depends on `libhiprtc7` and turns off flash attention and composable-kernel.[1][13] ROCm 10.2.0's framework line is PyTorch 2.15.0.[9] Do not install a second PyTorch beside it.

`make all` installs the vendor apps as well as the host stack: Strata AppImage, Unsloth deb, MLX gfx1151 zip, the AMD vLLM container, the SGLang gfx1151 image, LM Studio, Lemonade, and both USB4 RDMA stacks. GTT stays out. Do not build Strata from source in `make all`; that would pull a second ROCm.

Both RDMA stacks are installed. They are not loaded together. `thunderbolt-ibverbs` is the GitHub-release DKMS deb plus its `libibverbs` provider deb. Do not clone that repo and do not `make dkms-add`. `usb4-rdma` is compiled, because it has no release package.[32][33]

llama.cpp has one build: tag `v1.1.0` plus `patches/rdna-boosts-v1.1.0.patch`. No second tag, no second prefix.

The host is Ubuntu Server 26.10. It does not install a kernel and does not edit GRUB. It fails if the running kernel is older than 7.0.0-15. Device nodes are reached through the `render` and `video` groups, not a desktop seat ACL. AMD publishes no `ubuntu2610` package index, so the ROCm apt URI stays `https://stable.repo.amd.com/rocm/core/packages/ubuntu2604/`.

## Version conflicts

| Asked for | What is actually published | Decision |
| --- | --- | --- |
| ROCm 10.02 | AMD documents `sudo apt install amdrocm10.2-gfx1151` for ROCm 10.2.0, including the gfx1151 meta package.[2] Ubuntu's `rocm` package is 7.1.0-0ubuntu6.[11] Canonical says 26.04 shipped ROCm 7.1.0 and the next archive update they are working on is 7.2, not 10.x.[4] | Decided. AMD apt only. |
| HIP 7.18 | ROCm 10.2.0 ships HIP 7.17.0 (up from 7.16.0), for Instinct, Radeon, and Ryzen.[9] Ubuntu `hipcc` is 7.1.1+dfsg-0ubuntu1.[12] No HIP 7.18 package turned up. | Decided. HIP 7.17 from `amdrocm10.2`. Do not build HIP from source. |
| PyTorch 2.9.1 via `python3-torch-rocm` | The Resolute package is 2.9.1+dfsg-1~exp2ubuntu2 and depends on `libhiprtc7`.[1][13] Its changelog turns off composable-kernel and flash attention because they are missing on ROCm 7.1.[1] | Decided. Do not install it. |
| Kernel 7.0.0-15 OEM, floor 6.14-1018 | AMD's validated Ryzen driver for this ROCm is the Ubuntu 26.04.1 inbox kernel 7.0, not a DKMS module.[9] The generic `linux` meta in resolute-updates is 7.0.0-44.44.[28] `linux-oem-7.0` is 7.0.0-1018.18 in resolute-updates and 7.0.0-1017.17 in security.[5] `7.0.0-15` is an early generic ABI, not the current OEM package version (`7.0.0-1015.15` would show up as `7.0.0-1015-oem`). | Decided. Floor-check only. Do not install a kernel. Do not downgrade. Do not install `linux-oem-7.0` or `amdgpu-dkms`. |
| Python 3.14 | `python3` in Resolute is 3.14.3-0ubuntu2 and depends on `python3.14`.[10] | Distro package. Delete the deadsnakes target. |

## Package or compile

| Target | Verdict | Why |
| --- | --- | --- |
| OS check, build tools, Vulkan ICD | Package | `build-essential`, `cmake`, `ninja-build`, `git`, `mesa-vulkan-drivers`, `libvulkan-dev`, `glslc`, `python3`, `python3-venv`, `python3-pip`. |
| GPU firmware and NPU firmware | Package | `linux-firmware` pulls `linux-firmware-amd-graphics` and `linux-firmware-amd-misc` ("Firmware for AMD NPU accelerators").[14] Stop fetching MES blobs by hand unless a required file is absent after that install. |
| ROCm 10.2 + gfx1151 + HIP | AMD package | `amdrocm10.2` and `amdrocm10.2-gfx1151`, plus the developer meta (`core-dev` / the apt equivalent) so later HIP builds see headers.[2] Inbox kernel. No DKMS.[9] |
| XDNA kernel driver | Package (inbox) | Ubuntu 25.04's 6.14 kernel already contains `amdxdna`. A 7.0 inbox kernel is past that.[16] |
| XDNA userspace (XRT shim) | Compile | The kernel module is in-tree. The XRT SHIM still comes from `amd/xdna-driver`.[16] An in-tree module can be older than the shim and return `EOPNOTSUPP` on telemetry ioctls; basic exec still works. Build the shim. Do not replace the inbox module unless telemetry is required. |
| `rdma-core`, `perftest` | Package, incomplete | Resolute has `rdma-core` 61.0-2ubuntu3.[15] That is standard verbs userspace. It does not create a USB4 HCA. |
| `thunderbolt-ibverbs` | Vendor DKMS deb | GitHub releases ship `thunderbolt-ibverbs-dkms_<ver>_all.deb` and `usb4-rdma-provider_<ver>_amd64.deb`. The DKMS package builds the module against the running kernel. Needs Linux 6.14+.[33] Do not build it from a git checkout. The author calls it a research driver: buggy, insecure, not for production.[33] |
| `han-minhee/usb4-rdma` | Compile | Userspace daemon, libfabric provider, RCCL/NCCL net plugin, and a llama.cpp RPC adapter. Not a distro package.[17] |
| `rocm-ai/rdma-usb4` | Drop | That GitHub URL returns 404. Do not depend on it. |
| llama.cpp | Compile | No Ubuntu package provides HIP + Vulkan + RPC + `gfx1151` together. Upstream documents building more than one GPU backend in one binary (`GGML_HIP` and `GGML_VULKAN`).[20] There is no `GGML_RDMA` switch. RDMA is the external adapter, not a cmake flag. |
| Strata | Package for the app; compile only as a second, optional target | The Linux AppImage recognizes `gfx1151` and PCI `1002:1586` and does not need a system ROCm build.[19] A from-source engine is HIP-only, wants a ROCm 7.14.1 TheRock tree, and a hipBLASLt table tagged `100401`. That table is rejected for any other hipBLASLt version.[19] Building it against ROCm 10.2 drops the tuning table. |
| Unsloth | Package | Linux deb and AppImage from the GitHub release. Not a HIP/Vulkan compile. The code-install path documented on the README uses Python 3.13, not 3.14.[25] |
| MLX (`lemon-mlx-engine`) | Package (release zip) | Upstream quick start is a prebuilt `*gfx1151*` zip. The binary is static and does not link the system ROCm.[27] |
| vLLM | Vendor container, not a source build | AMD's documented image is `rocm/vllm:rocm10.2.0_ubuntu24.04_py3.14-pytorch_2.14.0_vllm-0.32.0`.[21] A pip install is the other documented path and pins PyTorch `2.14.0+rocm10.2.0`; the verify snippet reports HIP 7.17.26434.[21] The extracted page showed device extras for other GFX targets, not a confirmed `device-gfx1151` URL. Confirm that extra before writing the pip target. The container does not add Vulkan or USB4 RDMA. |
| SGLang | Vendor image | Strix Halo is not covered by the Instinct `rocm.Dockerfile`. Use `rocm/sgl-dev:*gfx1151*`. The image sets `SGLANG_USE_AITER=0`. Do not pull `lmsysorg/sglang`. Do not apply the MI300X GRUB lines.[34] |
| LM Studio | Package / installer | Download page and `curl -fsSL https://lmstudio.ai/install.sh`.[24] Closed app. It cannot be compiled with HIP, RDMA, ROCm, and Vulkan flags. |
| Lemonade | Vendor package | Release page offers a Launchpad PPA for Ubuntu 24.04+ and an Ubuntu embeddable tarball. It bundles its own engines. It will not be linked against system ROCm 10.2. Re-read the release page at implementation time; two fetches of the same URL did not agree on the tag. |

"All engines compiled with HIP, RDNA, RDMA, ROCm, and Vulkan" cannot be met. llama.cpp can take HIP, Vulkan, and RPC in one build, with RDMA as a side adapter. Strata's source build is HIP-only and pinned to ROCm 7.14.1. vLLM and SGLang ship as ROCm containers without Vulkan. LM Studio, Unsloth, Lemonade, and the MLX zip are vendor binaries.

## Makefile

Drop Debian suite detection, the deadsnakes PPA, `amd_iommu=off`, the hand-rolled MES wget, the `ds4` and `tensorfold` targets, and the current `docker.sources` recipe (the heredoc is not valid Make, and it points at Ubuntu's Docker upstream for a suite the old file never set correctly).

Keep one prefix (`/usr/local` for things we compile, `/opt/strix-halo` for vendor trees and venvs) and one state dir (`/var/lib/strix-halo`).

### `preflight`

Fail if `/etc/os-release` `ID` is not `ubuntu` or `VERSION_ID` is not `26.10`. Fail if `uname -r` is older than 7.0.0-15. Warn, do not fail, if the flavour is `generic` rather than `oem`. Print the PCI ID from sysfs when present; do not require this development box to be the target.

### `host`

`preflight`, then:

- `apt-get install` the package row above, including `linux-headers-$(uname -r)` only because DKMS targets need them.
- `usermod -aG render,video` for the invoking user. `/dev/kfd` is `root:render` and a desktop seat ACL is not enough for a headless session.[6]
- Install firmware packages. Run `update-initramfs -u` only if a blob was actually added.
- Do not edit GRUB. Do not add a `gtt` target. `amd_iommu=off` disables the IOMMU. XDNA needs `CONFIG_AMD_IOMMU` and SVA; turning the IOMMU off breaks that path.[16] Strata's maintainers boot a 128 GB box with `ttm.pages_limit=29360128 ttm.page_pool_size=29360128` and `amd_iommu=off`, and they say both are only for GTT room, not for the engine to start.[19] Leave that to the operator.

### `rocm`

Register the ROCm 10.2 apt repo from the install page's "Register ROCm repositories" section. Do not reuse `debian12` / `debian13`. The 10.0-era host was `https://stable.repo.amd.com/rocm/core/packages/ubuntu2604/`.[6] Copy the 10.2 stanza from the docs at implementation time; do not invent it if the page has changed.

Install `amdrocm10.2` and `amdrocm10.2-gfx1151`, plus the developer component.[2] Hold or remove Ubuntu `rocm`, `hipcc`, and `libamdhip64-*` if they are already installed, so `hipconfig` cannot point at 7.1.

Check, after reboot: `amd-smi version` reports ROCm 10.2.0, `rocminfo` shows `gfx1151`, and `hipconfig` is 7.17.x rather than 7.1.x.[2][9] Do not set `HSA_OVERRIDE_GFX_VERSION`.

### `xdna`

Confirm `amdxdna` is loaded or loadable and that `linux-firmware-amd-misc` is installed. Build and install the XRT plugin deb from `amd/xdna-driver` with its bundled `xrt` submodule.[16] Check `/dev/accel/accel0` is `root:render`.

### `rdma`

Part of `make all`. Install both. Do not load both.

- Install `rdma-core` and `perftest` first.[15]
- `thunderbolt-ibverbs`: download the current GitHub release assets `thunderbolt-ibverbs-dkms_*_all.deb` and `usb4-rdma-provider_*_amd64.deb`, and `apt install` those two files. Prefer a resolute-named asset if the release has one. If `apt` refuses the provider deb, stop and print the asset name. Do not fall back to `git clone` or `make dkms-add`.[33] `make all` does not `modprobe` the module.
- `usb4-rdma`: build `han-minhee/usb4-rdma` and install the llama.cpp RPC adapter and the RCCL net plugin. Do not start `usb4-rdma-ctl` from `make all`.[32]
- A later `make rdma-load-ibverbs` may `modprobe thunderbolt_ibverbs` only when `usb4-rdma-ctl` is not running. `make rdma-load-usb4` may start the daemon only when that module is not loaded. Neither load target is in `make all`.

### `llama`

One build. Clone `ggml-org/llama.cpp`, check out tag `v1.1.0`, and apply `patches/rdna-boosts-v1.1.0.patch`. Do not track master. Do not install a second tree.

Configure with the ROCm 10.2 `hipconfig` on `PATH`. Enable these if that tagged tree still has the options; do not bump the tag to get one that is missing:

- `GGML_HIP=ON`
- `GPU_TARGETS=gfx1151` and `CMAKE_HIP_ARCHITECTURES=gfx1151`
- `GGML_VULKAN=ON`
- `GGML_RPC=ON`
- `CMAKE_BUILD_TYPE=Release`

Install to `/usr/local`. If the patch does not apply cleanly, stop. Do not fall back to an unpatched tag.

### Vendor targets, in `make all`

- `strata`: download the current Linux AppImage (`linux-x86_64-hip-halo`). Do not build ROCm 7.14.1 beside 10.2. `strata-src` stays a separate target and keeps that SDK under `$HOME/rocm`, off the default `PATH`.[19]
- `unsloth`: install `Unsloth-Desktop-Ubuntu.deb` from the latest release.[25]
- `mlx`: download the `*gfx1151*` zip from `lemonade-sdk/lemon-mlx-engine` and install it under `/opt/strix-halo/mlx`.[27]
- `vllm`: install Docker from the Ubuntu archive (`docker.io`, `docker-cli`, `docker-buildx`, `docker-compose-v2`), not Docker's upstream apt repo. Pull the ROCm 10.2 vLLM image and ship a `vllm-run` wrapper that passes `/dev/kfd` and `/dev/dri`.[21]
- `sglang`: pull the newest `rocm/sgl-dev` tag whose name contains `gfx1151`. Install `sglang-run` with `/dev/kfd`, `/dev/dri`, groups `video` and `render`, and `SGLANG_USE_AITER=0`. Do not pull `lmsysorg/sglang`. Do not build `rocm.Dockerfile`.[34]
- `lmstudio`: run the upstream install script if it can run non-interactively. If it needs a TTY, fail with the asset URL instead of hanging `make all`.[24]
- `lemonade`: add the Launchpad PPA the current release page names for Ubuntu 24.04+, or unpack the Ubuntu embeddable tarball. Do not compile Lemonade against system ROCm. Re-read the release page at implementation time; do not pin a tag.

`make all` is `host rocm xdna llama rdma strata unsloth mlx vllm lmstudio lemonade sglang`. GTT stays out. `rdma` installs both stacks and loads neither.

## Bootstrap script

`setup.sh` in the repo root:

1. Require Ubuntu Server 26.10. Refuse anything else.
2. Install `git` and `ca-certificates` if missing.
3. Clone or fast-forward this repo to a fixed ref (tag or full SHA, not `main` floating) under `$HOME/src/strix-halo-ubuntu`, overridable by the first argument.
4. Run `make -C "$DEST" all`, then `make -C "$DEST" test`.

A one-line `curl | sh` is fine as a pointer at the raw script on that same ref. The script itself must not pipe a second downloaded script to a shell. It clones, then runs Make.

## Install test

`docker-compose.yml` in the repo root. `make test` runs `docker compose -f docker-compose.yml up --abort-on-container-exit --exit-code-from install-files`. Docker is the Ubuntu archive `docker-compose-v2` already installed by `vllm`. The file does not install packages, does not pull a second ROCm, and does not `modprobe` anything.

Two services, both `restart: "no"`:

- `install-files`. Image `ubuntu:26.10`. No devices. Read-only binds of `/usr/local`, `/opt/strix-halo`, `/var/lib/dpkg/status`, and `/proc/modules`. Exit 0 only when all of these are true: `llama-cli` is on the bind, the MLX tree is under `/opt/strix-halo/mlx`, `python3-torch-rocm` is absent from dpkg status, `thunderbolt-ibverbs-dkms` is present, and `/proc/modules` does not list `thunderbolt_ibverbs`. Do not start `usb4-rdma-ctl`.
- `gpu`. Same image the `vllm` target already pulls. Pass `/dev/kfd` and `/dev/dri`, and add groups `render` and `video`.[21] Command is `rocminfo` must print `gfx1151`, and `hipconfig` must print `7.17`. Do not set `HSA_OVERRIDE_GFX_VERSION`. Do not run a model. If that image has no `rocminfo` or `hipconfig`, the service fails. Do not switch to another image.

`gpu` is not the `--exit-code-from` service. A seat ACL can hide `/dev/kfd` without meaning the files were not installed. `make test` still runs it and prints its status. The compose file does not pull `lmsysorg/sglang`.[23]

## Current Makefile, what changes

The file header, suite map, deadsnakes block, GRUB `amd_iommu=off` / hardcoded `amdgpu.gttsize=126976` / `ttm.pages_limit=32505856`, Docker upstream repo, and the `ds4` / `tensorfold` help text all go. llama.cpp stays pinned to v1.1.0 and keeps `patches/rdna-boosts-v1.1.0.patch` as its only build. Groups and `/dev/kfd` access stay. GRUB edits go away and are not replaced.

## Checks

After `make host rocm` and a reboot on the target box:

- `uname -r` is 7.0 or newer, not older than 7.0.0-15.
- `rocminfo` lists `gfx1151` and does not need `HSA_OVERRIDE_GFX_VERSION`.
- `amd-smi version` reports ROCm 10.2.0.[2]
- `hipconfig` is 7.17.x, not 7.1.x.[9][12]
- `dpkg -l python3-torch-rocm` is not installed.
- `/dev/kfd` and `/dev/accel/accel0` are group `render`.
- `llama-cli --list-devices` shows a HIP device and a Vulkan device.
- XDNA: the shim loads and a trivial XRT query does not require a DKMS `amdxdna` replacement.
- RDMA: both packages are installed. `ibv_devices` shows `usb4_rdma0` only after `make rdma-load-ibverbs` and only when a second host and a cable are present.[33] Do not fail `make all` on a single machine for that.

## Open points

Stack is decided. AMD ROCm 10.2, HIP 7.17, no Ubuntu `python3-torch-rocm`. `make all` installs Strata, Unsloth, MLX, the vLLM container, the SGLang gfx1151 image, LM Studio, Lemonade, and both USB4 RDMA stacks. llama.cpp is v1.1.0 plus the rdna-boosts patch, and nothing else. The host does not install a kernel and does not edit GRUB. `thunderbolt-ibverbs` is the release DKMS deb, not a git build. The two RDMA stacks are installed and not loaded together. `docker-compose.yml` tests that install. `make test` does not load either RDMA stack.

No open choices.

## Sources

[1] https://ubuntuupdates.org/package/core/resolute/universe/base/python3-torch-rocm
[2] https://rocm.docs.amd.com/en/docs-10.2.0/install/rocm.html
[4] https://ubuntu.com/blog/amd-rocm-on-ubuntu
[5] https://packages.ubuntu.com/linux-oem-7.0
[6] https://github.com/humedini/z13-strix-halo-llm/blob/main/docs/03-rocm.md
[9] https://rocm.docs.amd.com/en/latest/about/release-notes.html
[10] https://packages.ubuntu.com/resolute/python3
[11] https://packages.ubuntu.com/resolute/rocm
[12] https://packages.ubuntu.com/resolute/hipcc
[13] https://packages.ubuntu.com/resolute/python3-torch-rocm
[14] https://packages.ubuntu.com/resolute/linux-firmware
[15] https://packages.ubuntu.com/resolute/rdma-core
[16] https://github.com/amd/xdna-driver
[17] https://github.com/han-minhee/usb4-rdma
[19] https://raw.githubusercontent.com/Niko1221/Strata/main/docs/STRIX_HALO.md
[20] https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md
[21] https://rocm.docs.amd.com/projects/ai-ecosystem/en/latest/inference/vllm.html
[23] https://github.com/sgl-project/sglang
[24] https://lmstudio.ai/download
[25] https://github.com/unslothai/unsloth
[27] https://github.com/valentijnvenus/MLX-Engine-ROCm-Strix-Halo
[28] https://ubuntuupdates.org/package/core/resolute/main/updates/linux
[32] https://raw.githubusercontent.com/han-minhee/usb4-rdma/main/README.md
[33] https://raw.githubusercontent.com/hellas-ai/thunderbolt-ibverbs/main/README.md
[34] https://docs.sglang.io/docs/hardware-platforms/amd_gpu
