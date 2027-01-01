#!/usr/bin/bash
# SPDX-License-Identifier: CC0-1.0
# Standalone: never source a checkout or user config from the system service.
set -euo pipefail
export PATH=/usr/bin:/bin

store() {
    /usr/bin/alsactl store
}

restore_policy() {
    local path failed=0
    for path in "${changed[@]}"; do
        printf 'auto\n' >"$path" || failed=1
    done
    if ((failed)); then
        echo 'PX13: failed to restore amplifier power policy' >&2
        exit 1
    fi
}

guarded_store() {
    local sys=$1 dev policy
    local -a amps=()
    if [[ ! -r $sys/class/dmi/id/board_name || $(<"$sys/class/dmi/id/board_name") != HN7306EA ]]; then
        store
        return
    fi
    for dev in "$sys"/bus/soundwire/devices/sdw:*; do
        if [[ $(readlink "$dev/driver") == */slave-tas2783 ]]; then
            amps+=("$dev")
        fi
    done
    if ((${#amps[@]} != 2)); then
        echo 'PX13: expected two TAS2783 drivers; retaining existing ALSA state' >&2
        return 1
    fi
    changed=()
    trap restore_policy EXIT
    trap 'exit 1' HUP INT TERM
    for dev in "${amps[@]}"; do
        policy=$dev/power/control
        case $(<"$policy") in
        auto)
            changed+=("$policy")
            printf 'on\n' >"$policy"
            ;;
        on) ;;
        *)
            echo 'PX13: unexpected power policy; retaining existing ALSA state' >&2
            return 1
            ;;
        esac
    done
    for dev in "${amps[@]}"; do
        if [[ $(<"$dev/status") != Attached || $(<"$dev/power/runtime_status") != active ]]; then
            echo 'PX13: amplifier not ready; retaining existing ALSA state' >&2
            return 1
        fi
    done
    store
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    guarded_store /sys
fi
