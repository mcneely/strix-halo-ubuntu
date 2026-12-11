# strix-halo-ubuntu

Ubuntu Server 26.10 installer for an AMD Ryzen AI MAX+ 395 / Radeon 8060S (1002:1586, gfx1151) machine. No Nix. No GRUB edits.

## Layout

- `AGENTS.md` — conventions agents must follow in this repo.
- `Makefile` — targets: `all`, `preflight`, `host`, `rocm`, `xdna`, `llama`, `rdma`, `rdma-load-ibverbs`, `strata`, `unsloth`, `mlx`, `vllm`, `lmstudio`, `lemonade`, `sglang`, `test`.
- `setup.sh` — clones a pinned ref and runs `make all`. Does not run `make test`.
- `docker-compose.yml` — install check target; does not load a RDMA module.
- `scripts/` — one script per target; `common.sh` holds shared helpers.

## Install

`setup.sh` requires `STRIX_HALO_REF` set to a tag or full SHA — a floating branch is rejected by its own check. `STRIX_HALO_REPO` defaults to this repo. It runs `make all`, which now loads `thunderbolt_ibverbs` on the target machine — not just installs packages. Note this when you pin a ref for a machine you don't control.

```sh
STRIX_HALO_REF=<tag-or-full-SHA> sh setup.sh
```

Optionally override `STRIX_HALO_REPO` to install a different source. To install manually, clone the repo at that ref and run:

```sh
make all
```

## Environment

- `PREFIX` (default `/usr/local`), `OPT` (default `/opt/strix-halo`), `STATE` (default `/var/lib/strix-halo`) — install roots.
- `VLLM_IMAGE` (default `rocm/vllm:rocm10.2.0_ubuntu24.04_py3.14-pytorch_2.14.0_vllm-0.32.0`) — image used by the `vllm` target.
- `GH_TOKEN` or `GITHUB_TOKEN` — optional GitHub API token for release lookups.
- `HSA_OVERRIDE_GFX_VERSION` must be unset — the ROCm target dies if it is set.

## Notes

- Device access is via the `render` and `video` groups; changes to group membership need a re-login.
- `make test` is separate: it requires Docker and the GPU, and does not load a RDMA module.
- `make all` installs RDMA (`rdma`) and then loads `thunderbolt_ibverbs` via `rdma-load-ibverbs`.
