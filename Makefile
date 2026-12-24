# Ubuntu Server 26.10 installer for a Ryzen AI MAX+ 395 / Radeon 8060S (gfx1151).
# Do not edit GRUB from this file.

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
SCRIPTS := $(ROOT)/scripts

.PHONY: all help preflight host rocm xdna llama rdma rdma-load-ibverbs strata unsloth mlx vllm lmstudio lemonade sglang gaia gufo strixfold strixfold-up qemu-install test

all: host rocm xdna llama rdma gaia gufo strixfold strata unsloth mlx vllm lmstudio lemonade sglang

help:
	@echo "make all"
	@echo "  host rocm xdna llama rdma gaia gufo strixfold strata unsloth mlx vllm lmstudio lemonade sglang"
	@echo "make rdma-load-ibverbs   load thunderbolt_ibverbs; refuses while thunderbolt_net is up"
	@echo "make strixfold-up        bring up thunderbolt0/1; refuses while thunderbolt_ibverbs is configured"
	@echo "make qemu-install      host packages for make test (qemu-system-x86, qemu-utils, xorriso); not part of make all"
	@echo "make test    throwaway QEMU VM runs make all; does not modify the host"

preflight:
	chmod +x "$dest/scripts/*.sh"
	$(SCRIPTS)/preflight.sh

host: preflight strixfold-setup
	$(SCRIPTS)/host.sh

rocm: preflight
	$(SCRIPTS)/rocm.sh

xdna: host
	$(SCRIPTS)/xdna.sh

llama: rocm
	$(SCRIPTS)/llama.sh

rdma: host
	$(SCRIPTS)/rdma.sh install

rdma-load-ibverbs: rdma
	$(SCRIPTS)/rdma.sh load-ibverbs

strata:
	$(SCRIPTS)/vendors.sh strata

unsloth:
	$(SCRIPTS)/vendors.sh unsloth

mlx:
	$(SCRIPTS)/vendors.sh mlx

vllm:
	$(SCRIPTS)/vendors.sh vllm

lmstudio:
	$(SCRIPTS)/vendors.sh lmstudio

lemonade:
	$(SCRIPTS)/vendors.sh lemonade

sglang:
	$(SCRIPTS)/sglang.sh

strixfold-setup:
	$(SCRIPTS)/strixfold.sh setup

strixfold:
	$(SCRIPTS)/strixfold.sh up

gaia: preflight
	$(SCRIPTS)/gaia.sh

gufo: preflight
	$(SCRIPTS)/gufo.sh

qemu-install:
	$(ROOT)/test/qemu-install.sh

test:
	$(ROOT)/test/vm.sh
