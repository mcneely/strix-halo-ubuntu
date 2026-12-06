#!/bin/sh
set -eu
. "$(dirname "$0")/common.sh"
require_ubuntu_2610
kernel_ok
warn_flavour
print_pci
