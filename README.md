# strix-halo-ubuntu

Ubuntu Server 26.10 installer for an AMD Ryzen AI MAX+ 395 / Radeon 8060S (1002:1586, gfx1151) machine. No Nix. No GRUB edits.

## Layout

- `AGENTS.md` — conventions agents must follow in this repo.
- `Makefile` — targets: `all`, `preflight`, `host`, `rocm`, `xdna`, `llama`, `rdma`, `gaia`, `gufo`, `strixfold`, `strata`, `unsloth`, `mlx`, `vllm`, `lmstudio`, `lemonade`, `sglang`, `test`. `rdma-load-ibverbs` and `strixfold-up` are not part of `all`.
- `setup.sh` — clones this repo at `master` and runs `make all`. Does not run `make test`.
- `docs/testing.md` — `make test` runs `make all` in a throwaway QEMU VM. `make qemu-install` installs the host packages that VM needs. Neither is part of `make all`.
- `scripts/` — one script per target; `common.sh` holds shared helpers.

## Install
```sh
curl -fsSL https://raw.githubusercontent.com/mcneely/strix-halo-ubuntu/refs/heads/master/setup.sh | sh
```

Optionally override `STRIX_HALO_REPO` to install a different source. To install manually, clone the repo at `master` and run:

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
- `make test` boots a throwaway QEMU VM and runs `make all` there (see `docs/testing.md`). It does not change this machine. Without the gfx1151 device and Thunderbolt fabric the guest fails; that failure is the result.
- `make all` installs RDMA and StrixFold and does not load either. `thunderbolt_ibverbs` blacklists `thunderbolt_net`; StrixFold's `thunderbolt0`/`thunderbolt1` links need that driver. `make rdma-load-ibverbs` and `make strixfold-up` each refuse while the other is active.
