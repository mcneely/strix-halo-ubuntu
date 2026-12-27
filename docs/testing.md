# Testing

`make test` boots a throwaway QEMU VM (Ubuntu 26.10 server cloud image) and
runs `make all` inside it. The host is not installed to. Docker is not the
test method.

## Why a VM

Installer targets change the machine they run on: apt, kernel headers, DKMS,
kernel modules, `/opt/strix-halo`, `/var/lib/strix-halo`, sudo, and group
membership. A container shares the host kernel, so those steps cannot be
tested there. The VM is disposable; `test/vm.sh` deletes the overlay on exit.

## What it does

`test/vm.sh`:

1. Requires `qemu-system-x86_64`, `qemu-img`, `xorriso`, `curl`, `python3`,
   and a readable/writable `/dev/kvm`. It does not install those.
2. Downloads the Ubuntu 26.10 server cloud image (or reuses `IMAGE_CACHE`)
   and checks the qcow2 magic plus the published `SHA256SUMS`.
3. Builds a thin qcow2 overlay (`VM_DISK`, default 64G) and a cloud-init seed
   from `test/guest-init.sh`.
4. Serves an archive of `Makefile`, `setup.sh`, `AGENTS.md`, `README.md`,
   `scripts/`, `patches/`, `docs/`, and `test/` to the guest.
5. The guest grows its root filesystem, then `test/guest-run.sh` runs `make all`.
   `make all` runs `rdma.sh install` (donnerkeule's Strix Halo installer: it
   does not load `thunderbolt_ibverbs`). It also runs `thunderbolt.sh net`
   because `thunderbolt-net` is part of `make all`. `strixfold` runs
   `strixfold.sh setup`. `host` is last and runs `shutdown -hr now`.
   `make thunderbolt-ibverbs` and `make thunderbolt-toggle` are not part of `make all`.
   USB4 H2H runs only when the board name is `AXB35-02`; this guest is not that board.
6. If `make all` reaches `host.sh`, that script runs `shutdown -hr now` and
   does not return. Otherwise the guest prints `GUEST-RESULT: PASS` when
   `make all` exits 0, or `GUEST-RESULT: FAIL` otherwise, then powers off.

`make test` exits 0 on PASS, 1 on FAIL or a missing marker, and 2 when the
host cannot start the VM.

A guest without the gfx1151 GPU and the Thunderbolt fabric will fail targets
that need that hardware. That FAIL is the result. Preflight is not a pass
for the installer.

## Requirements

Host packages for the harness: `make qemu-install` (`qemu-system-x86`, `qemu-utils`, `xorriso`, `curl`, `python3`). It is not part of `make all`. It does not change `/dev/kvm` permissions. If it adds your user to group `kvm`, open a new login before `make test`.

Overrides: `IMAGE_URL`, `SUMS_URL`, `IMAGE_CACHE`, `VM_SECONDS` (default
21600), `VM_MEM` (default 6G; refused if it would leave under 4G MemAvailable), `VM_CPUS` (default 4), `VM_DISK` (default 64G),
`PORT` (default 18080).

## What is not covered

Passing `make test` means `make all` finished inside this VM. It does not
prove the gfx1151 device, the RDMA fabric, or the Thunderbolt cables on the
target machine. Those stay manual checks on the hardware.
