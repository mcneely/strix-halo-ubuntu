#!/bin/bash
# Runtime performance knobs. Not persistent: kernel cmdline and sysctl come
# from scripts/host.sh. Run on the target host with sudo.
set -euo pipefail
shopt -s nullglob

# Force all gpus into high-power mode
for card in /sys/class/drm/card*/device/power_dpm_force_performance_level; do
    echo high | sudo tee "$card" >/dev/null
done

# Disable autosuspend for the Thunderbolt networking devices
for i in /sys/bus/thunderbolt/devices/*/power/control; do
    echo on | sudo tee "$i" >/dev/null
done

# Force CPU in high-power governance mode even if system doesn't have it set
for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
    echo performance | sudo tee "$f" >/dev/null
done
