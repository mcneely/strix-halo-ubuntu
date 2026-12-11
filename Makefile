# Ubuntu Server 26.10 installer for a Ryzen AI MAX+ 395 / Radeon 8060S (gfx1151).
# Decisions are in MVP.md. Do not edit GRUB from this file.

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
SCRIPTS := $(ROOT)/scripts

.PHONY: all help preflight host rocm xdna llama rdma rdma-load-ibverbs rdma-load-usb4 \
	strata unsloth mlx vllm lmstudio lemonade sglang test

all: host rocm xdna llama rdma strata unsloth mlx vllm lmstudio lemonade sglang

help:
	@echo "make all"
	@echo "  host rocm xdna llama rdma strata unsloth mlx vllm lmstudio lemonade sglang"
	@echo "make test    docker compose install check"
	@echo "make rdma-load-ibverbs | rdma-load-usb4"

preflight:
	$(SCRIPTS)/preflight.sh

host: preflight
	$(SCRIPTS)/host.sh

rocm: preflight
	$(SCRIPTS)/rocm.sh

xdna: host
	$(SCRIPTS)/xdna.sh

llama: rocm
	$(SCRIPTS)/llama.sh

rdma: host
	$(SCRIPTS)/rdma.sh install

rdma-load-ibverbs:
	$(SCRIPTS)/rdma.sh load-ibverbs

rdma-load-usb4:
	$(SCRIPTS)/rdma.sh load-usb4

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

test: vllm
	docker compose -f $(ROOT)/docker-compose.yml up --abort-on-container-exit --exit-code-from install-files install-files
	-VIDEO_GID=$$(getent group video | cut -d: -f3); RENDER_GID=$$(getent group render | cut -d: -f3); \
	 VIDEO_GID=$${VIDEO_GID:-video} RENDER_GID=$${RENDER_GID:-render} \
	 docker compose -f $(ROOT)/docker-compose.yml up --abort-on-container-exit gpu
	@echo "gpu status is printed above and is not the make test result"
