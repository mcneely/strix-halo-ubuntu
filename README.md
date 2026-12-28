# strix-halo-ubuntu

Ubuntu Server 26.10 installer for an AMD Ryzen AI MAX+ 395 / Radeon 8060S (1002:1586, gfx1151) machine. No Nix. `host.sh` sets one GRUB cmdline line: `quiet amdgpu.gttsize=126976 ttm.pages_limit=32505856`.

## Layout

- `AGENTS.md` — conventions agents must follow in this repo.
- `Makefile` — `all` depends on `rocm`, `xdna`, `llama`, `rdma`, `gaia`, `gufo`, `thunderbolt-net`, `strata`, `unsloth`, `mlx`, `vllm`, `lmstudio`, `lemonade`, `sglang`, `strixfold`, `host`, in that order. `strixfold` runs `scripts/strixfold.sh setup`. `host` runs `scripts/host.sh` and is last. `rdma` runs `scripts/rdma.sh install`. `thunderbolt-net` runs `scripts/thunderbolt.sh net`. `thunderbolt-ibverbs` and `thunderbolt-toggle` are not dependencies of `all`.
- `setup.sh` — clones this repo at `master` and stops. Does not run `make all` or `make test`; `make all` is a manual step after the clone.
- `docs/testing.md` — `make test` runs `make all` in a throwaway QEMU VM. `make qemu-install` installs the host packages that VM needs. Neither is part of `make all`.
- `scripts/` — one script per target; `_shared/common.sh` holds shared helpers.

## Install
```sh
curl -fsSL https://raw.githubusercontent.com/mcneely/strix-halo-ubuntu/refs/heads/master/setup.sh | sh
```

`setup.sh` clones the repo and stops — it does not install anything. After it finishes, run the install manually:

```sh
make -C ~/strix-halo-ubuntu all
```

Optionally override `STRIX_HALO_REPO` to install a different source, and pass a destination as the first argument to `setup.sh`. To install manually, clone the repo at `master` and run `make all` in it.

## Environment

- `PREFIX` (default `/usr/local`), `OPT` (default `/opt/strix-halo`), `STATE` (default `/var/lib/strix-halo`) — install roots.
- `VLLM_IMAGE` (default `rocm/vllm:rocm10.2.0_ubuntu24.04_py3.14-pytorch_2.14.0_vllm-0.32.0`) — image used by the `vllm` target.
- `GH_TOKEN` or `GITHUB_TOKEN` — optional GitHub API token for release lookups.
- `HSA_OVERRIDE_GFX_VERSION` must be unset — the ROCm target dies if it is set.

## Notes

- Device access is via the `render` and `video` groups; changes to group membership need a re-login.
- `make test` boots a throwaway QEMU VM and runs `make all` there (see `docs/testing.md`). It does not change this machine. Without the gfx1151 device and Thunderbolt fabric the guest fails; that failure is the result.
- `make rdma` checks out donnerkeule and runs `tools/install-strix-halo.sh` with no flags: `thunderbolt_ibverbs`, `thunderbolt-ringfix`, and USB4 H2H only when the board name is `AXB35-02` (Bosgame M5). It does not load `thunderbolt_ibverbs`, does not blacklist `thunderbolt_net`, and does not change the kernel command line.
- `make all` runs that install. It also runs `thunderbolt.sh net` because `thunderbolt-net` is part of `all`. `make thunderbolt-ibverbs` is not part of `all`. `make thunderbolt-toggle` tears the active side down and starts the other, or releases both when the side is off. It is not part of `all`.
