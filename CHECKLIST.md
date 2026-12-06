# Implementation checklist

Source: `MVP.md`. An item is `[x]` when its file is written and `bash -n` or `make -n` has been run.

- [x] Makefile drops Debian suite detection, deadsnakes, GRUB edits, MES wget-by-default, `ds4`, `tensorfold`, and the Docker upstream repo
- [x] `preflight` refuses a non-Ubuntu host, a VERSION_ID other than 26.10, and a kernel older than 7.0.0-15. Version gate is logic-tested in a stub harness, not a live install.
- [x] `host` installs packages, groups, and firmware, and does not edit GRUB
- [x] `rocm` uses the published AMD ubuntu2604 index (no ubuntu2610 index exists), removes archive ROCm, installs `amdrocm10.2` and `amdrocm10.2-gfx1151`. Not live-tested.
- [x] `xdna` builds the XRT shim and does not replace the inbox `amdxdna` module
- [x] `llama` is v1.1.0 plus `patches/rdna-boosts-v1.1.0.patch` only
- [x] `rdma` installs the thunderbolt DKMS deb and compiles `usb4-rdma`, and loads neither
- [x] `rdma-load-ibverbs` and `rdma-load-usb4` exist and refuse to run together
- [x] `strata` downloads the `linux-x86_64-hip-halo` release asset
- [x] `unsloth` installs `Unsloth-Desktop-Ubuntu.deb` from the latest release
- [x] `mlx` installs the gfx1151 zip under `/opt/strix-halo/mlx`
- [x] `vllm` uses Ubuntu archive Docker and the ROCm 10.2 image
- [x] `sglang` pulls `rocm/sgl-dev:*gfx1151*` and is in `make all`
- [x] `lmstudio` runs only if the installer can do so without a TTY
- [x] `lemonade` reads the current release page and does not pin a disagreed tag
- [x] `make all` is host, rocm, xdna, llama, rdma, strata, unsloth, mlx, vllm, lmstudio, lemonade, sglang
- [x] `setup.sh` clones a pinned ref and runs `make all` then `make test`
- [x] `docker-compose.yml` and `make test` check the install and do not load RDMA
