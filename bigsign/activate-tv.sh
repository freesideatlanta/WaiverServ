#!/usr/bin/env bash
set -euo pipefail

cec() {
    timeout 10 cec-ctl -s -d /dev/cec0 "$@"
}

address=$(cec -x)
case "$address" in
    ''|f.f.f.f|0.0.0.0)
        # Some TVs drop HDMI hotplug in standby. Wake as an unregistered source.
        cec -f 15 -t 0 --image-view-on
        exit 1 ;;
esac

cec --playback --osd-name BigSign
cec -t 0 --image-view-on

# Repeat while the TV wakes so it does not miss the input announcement.
for _ in 1 2 3; do
    sleep 2
    cec --active-source "phys-addr=$address"
done

[[ ${1:-} == --monitor ]] || exit 0

# Exit to let systemd reactivate on standby or reconnect. Some TVs never reply.
missed=0
while sleep 10; do
    [[ $(cec -x) == "$address" ]] || break
    power=$(cec -t 0 --give-device-power-status || true)
    case "$power" in
        *standby*) break ;;
        *pwr-state*)
            (( missed >= 2 )) && break
            missed=0 ;;
        *) missed=$((missed + 1)) ;;
    esac
done
