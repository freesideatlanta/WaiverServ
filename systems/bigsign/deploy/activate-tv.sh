#!/usr/bin/env bash
set -euo pipefail

address=$(cec-ctl -s -d /dev/cec0 -x)
case "$address" in
    ''|f.f.f.f|0.0.0.0) exit 1 ;;
esac

cec-ctl -s -d /dev/cec0 --playback --osd-name BigSign
cec-ctl -s -d /dev/cec0 -t 0 --image-view-on

# Repeat while the TV wakes so it does not miss the input announcement.
for _ in 1 2 3; do
    sleep 2
    cec-ctl -s -d /dev/cec0 --active-source "phys-addr=$address"
done
