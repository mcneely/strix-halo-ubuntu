# strix-halo-debian

Ubuntu Server 26.10 installer for an AMD Ryzen AI MAX+ 395 with Radeon 8060S (gfx1151). No Nix.

## Layout

- `AGENTS.md` — conventions agents must follow in this repo.
- `MVP.md` — locked install decisions.
- `Makefile` — `make all`, then `make test`.
- `setup.sh` — clones a pinned ref and runs those two targets. Set `STRIX_HALO_REPO` and `STRIX_HALO_REF`.
- `docker-compose.yml` — install check. It does not load a RDMA module.

Install `curl -fsSL https://raw.githubusercontent.com/mcneely/strix-halo-ubuntu/refs/heads/master/setup.sh | sh`