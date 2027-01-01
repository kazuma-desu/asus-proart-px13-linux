#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/recover-speakers.sh
source scripts/guard-alsa-store.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
sys=$tmp/sys
alsa_state=$tmp/asound.state
board=$sys/class/dmi/id
bus=$sys/bus/soundwire/devices
mkdir -p "$board" "$bus"/sdw:{1,2,3}/power
echo HN7306EA >"$board/board_name"
for i in 1 2; do
    ln -s /fixture/slave-tas2783 "$bus/sdw:$i/driver"
    echo Attached >"$bus/sdw:$i/status"
    echo active >"$bus/sdw:$i/power/runtime_status"
    echo 0 >"$tmp/live$i"
done
echo auto >"$bus/sdw:1/power/control"
echo on >"$bus/sdw:2/power/control"
ln -s /fixture/rt721-sdca "$bus/sdw:3/driver"
echo auto >"$bus/sdw:3/power/control"
sink=alsa_output.fixture-amd_sdw.HiFi__Speaker__sink
err='slave-tas2783 private-host: ASoC error (-16): at soc_component_read_no_lock() for register:'
probe() {
    case $1 in
    amixer)
        [[ $4 == cget ]] || return 1
        local id=${5#name=tas2783-}
        echo '  ; type=INTEGER,access=rw,values=1,min=0,max=200,step=0'
        echo "  : values=$(<"$tmp/live${id%% *}")"
        ;;
    journalctl)
        printf '%s\n' "$err [0x0080001a]" 'Stopping Save/Restore Sound Card State...' \
            "$err [0x00800003]" "$err [0x0080001a]" "$err [0x008000ff]" \
            'Stopped Save/Restore Sound Card State.' "$err [0x00800003]"
        ;;
    pactl)
        if [[ $2 == get-default-sink ]]; then echo "$fixture_sink"; else echo 'Mute: yes'; fi
        ;;
    *) return 1 ;;
    esac
}
fixture_sink=$sink
fixture_state() {
    printf "state.other {\n control.1 {\n iface MIXER\n name 'tas2783-1 Speaker Volume'\n value 199\n }\n}\n"
    echo 'state.amdsoundwire {'
    for i in 1 2; do
        printf " control.%s {\n iface MIXER\n name 'tas2783-%s Speaker Volume'\n value %s\n }\n" "$((i + 40))" "$i" "${!i}"
    done
    echo '}'
}
fixture_state 0 180 >"$alsa_state"
report=$(speaker_report 2)
[[ $report == *'live=0 saved=0 (raw 0..200) CHECK live minimum CHECK saved minimum'* ]]
[[ $report == *'live=0 saved=180 (raw 0..200) CHECK live minimum MISMATCH'* ]]
[[ $report == *'amp=1 speaker=1 CHECK'* && $report != *private-host* ]]
[[ $(speaker_report 0) == *'live=? saved=0'* ]]

# Replace every write boundary. These fixtures must never operate real controls.
pactl() { echo "$*" >>"$tmp/actions"; }
amixer() {
    [[ $4 == cset && $5 == "name=tas2783-"[12]" Speaker Volume" ]] || return 1
    echo "$6" >"$tmp/live${5:13:1}"
}
if recover --apply 110 120; then exit 1; fi
fixture_state 0 0 >"$alsa_state"
if recover --apply 201 120; then exit 1; fi
fixture_sink=alsa_output.fixture-amd_sdw.HiFi__Headphones__sink
if recover --apply 110 120; then exit 1; fi
fixture_sink=$sink
echo HN7306WV >"$board/board_name"
if recover --apply 110 120; then exit 1; fi
echo HN7306EA >"$board/board_name"
echo suspended >"$bus/sdw:1/power/runtime_status"
if recover --apply 110 120; then exit 1; fi
echo active >"$bus/sdw:1/power/runtime_status"
[[ ! -e $tmp/actions ]]
recover --apply 110 120 >"$tmp/recovery.log"
[[ $(<"$tmp/actions") == "set-sink-mute $sink 1"$'\n'"set-sink-volume $sink 20%" ]]
[[ $(<"$tmp/live1") == 110 && $(<"$tmp/live2") == 120 ]]
if recover --apply 110 120; then exit 1; fi

store() {
    printf '%s %s %s\n' "$(<"$bus/sdw:1/power/control")" "$(<"$bus/sdw:2/power/control")" \
        "$(<"$bus/sdw:3/power/control")" >"$tmp/policies"
    return "$store_rc"
}
store_rc=0
(guarded_store "$sys")
[[ $(<"$tmp/policies") == 'on on auto' && $(<"$bus/sdw:1/power/control") == auto ]]
store_rc=7
rc=0
(guarded_store "$sys") || rc=$?
[[ $rc == 7 && $(<"$bus/sdw:1/power/control") == auto && $(<"$bus/sdw:2/power/control") == on ]]
store_rc=0
echo suspended >"$bus/sdw:1/power/runtime_status"
echo untouched >"$tmp/policies"
if (guarded_store "$sys") 2>"$tmp/guard.log"; then exit 1; fi
grep -Fq 'amplifier not ready' "$tmp/guard.log"
[[ $(<"$tmp/policies") == untouched && $(<"$bus/sdw:1/power/control") == auto ]]
echo OTHER >"$board/board_name"
(guarded_store "$sys")
[[ $(<"$tmp/policies") == 'auto on auto' ]]
echo 'PASS: TAS2783 diagnosis, muted recovery, ALSA stop window and temporary power policy'
