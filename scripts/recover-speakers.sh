#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/doctor.sh

recover() {
    local d count=0 sink i target
    if [[ $# != 3 || $1 != --apply ]]; then
        echo 'Usage: bash scripts/recover-speakers.sh --apply KNOWN_LEFT KNOWN_RIGHT (raw 1..200)' >&2
        return 2
    fi
    shift
    for target in "$@"; do
        [[ $target =~ ^([1-9][0-9]?|1[0-9][0-9]|200)$ ]] || return 2
    done
    [[ $(field "$sys/class/dmi/id/board_name" HN7306EA) == HN7306EA ]] || return 1
    for d in "$sys"/bus/soundwire/devices/sdw:*; do
        if [[ $(readlink "$d/driver" 2>/dev/null || :) == */slave-tas2783 ]]; then
            [[ $(field "$d/status" Attached) == Attached && $(field "$d/power/runtime_status" active) == active ]] || return 1
            ((count += 1))
        fi
    done
    [[ $count == 2 ]] || return 1
    sink=$(probe pactl get-default-sink) || return 1
    [[ $sink == alsa_output.*-amd_sdw.HiFi__Speaker__sink ]] || return 1
    for i in 1 2; do
        [[ $(live_speaker "$i") == 0 && $(saved_speaker "$i") == 0 ]] || return 1
    done
    # Keep the output muted until the owner explicitly unmutes after verification.
    pactl set-sink-mute "$sink" 1 || return 1
    echo 'Speakers muted. Leave muted if either control fails verification.'
    pactl set-sink-volume "$sink" 20% || return 1
    for i in 1 2; do
        [[ $(probe pactl get-sink-mute "$sink") == 'Mute: yes' ]] || return 1
        amixer -q -D hw:amdsoundwire cset "name=tas2783-$i Speaker Volume" "${!i}" || return 1
        [[ $(live_speaker "$i") == "${!i}" ]] || return 1
    done
    echo 'Verified both levels. Unmute manually at low volume; save only after listening.'
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    if ((EUID == 0)); then
        echo 'Run from your desktop session, not as root.' >&2
        exit 1
    fi
    recover "$@" || {
        echo 'Recovery incomplete. Check the model, active amps, HiFi route and both saved/live zeros with doctor:audio.' >&2
        exit 1
    }
fi
