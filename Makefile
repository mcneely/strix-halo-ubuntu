# Ubuntu Server 26.10 installer for a Ryzen AI MAX+ 395 / Radeon 8060S (gfx1151).
# Do not edit GRUB from this file.

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
SCRIPTS := $(ROOT)/scripts

.PHONY: all help preflight host rocm xdna llama rdma thunderbolt-ibverbs thunderbolt-net strata unsloth mlx vllm lmstudio lemonade sglang gaia gufo strixfold thunderbolt-toggle qemu-install test hermes high-perf

all: rocm xdna llama rdma gaia gufo thunderbolt-net strata unsloth mlx vllm lmstudio lemonade sglang strixfold host

help:
	@echo "make all"
	@echo "  rocm xdna llama rdma gaia gufo thunderbolt-net strata unsloth mlx vllm lmstudio lemonade sglang strixfold host"
	@echo "make rdma                 donnerkeule Strix Halo install (ringfix; USB4 H2H only on AXB35-02). Does not load thunderbolt_ibverbs."
	@echo "make thunderbolt-ibverbs  thunderbolt.sh ibverbs; refuses while thunderbolt_net is up"
	@echo "make thunderbolt-net      thunderbolt.sh net; refuses while thunderbolt_ibverbs is configured"
	@echo "make thunderbolt-toggle   switch between thunderbolt_ibverbs and thunderbolt_net"
	@echo "make qemu-install      host packages for make test (qemu-system-x86, qemu-utils, xorriso); not part of make all"
	@echo "make test    throwaway QEMU VM runs make all; does not modify the host"
	@echo "make hermes         install Hermes Agent; webapp and dashboard login hermes:hermes; not part of make all"
	@echo "make high-perf     force GPUs and CPUs to high-power mode at runtime; needs sudo; not part of make all"

preflight:
	chmod +x $(SCRIPTS)/*.sh
	$(SCRIPTS)/preflight.sh

host: preflight
	$(SCRIPTS)/host.sh

rocm: preflight
	$(SCRIPTS)/rocm.sh

xdna: preflight
	$(SCRIPTS)/xdna.sh

llama: rocm
	$(SCRIPTS)/llama.sh

rdma: preflight
	$(SCRIPTS)/rdma.sh install

thunderbolt-ibverbs: rdma
	$(SCRIPTS)/thunderbolt.sh ibverbs

thunderbolt-net:
	$(SCRIPTS)/thunderbolt.sh net

thunderbolt-toggle:
	$(SCRIPTS)/thunderbolt.sh toggle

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

strixfold: preflight
	$(SCRIPTS)/strixfold.sh setup

gaia: preflight
	$(SCRIPTS)/gaia.sh

gufo: preflight
	$(SCRIPTS)/gufo.sh

qemu-install:
	$(ROOT)/test/qemu-install.sh

hermes:
	$(SCRIPTS)/hermes.sh

high-perf:
	$(SCRIPTS)/high-perf.sh

test:
	$(ROOT)/test/vm.sh
