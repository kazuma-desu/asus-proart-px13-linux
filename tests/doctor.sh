#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/doctor.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
sys=$tmp/sys
proc=$tmp/proc
alsa_state=$tmp/absent.state

put() {
    mkdir -p "${1%/*}"
    printf '%s\n' "$2" >"$1"
}
expect_line() {
    if ! grep -Fq "$2" <<<"$1"; then
        echo "Missing doctor result: $2" >&2
        exit 1
    fi
}

# Only the system command boundary is replaced. Never query a runner's devices.
probe() {
    case "$1 $2" in
    'uname -r') echo 7.4.0-private-host ;;
    'pacman -Q') echo "$3 1.2.16.1-1" ;;
    'systemctl --user' | 'systemctl is-active') return 0 ;;
    'pactl get-default-sink') echo 'bluez_output.private-host' ;;
    'pactl get-default-source') echo px13_mic ;;
    'pw-link -l') printf '%s\n' "$fixture_links" ;;
    'journalctl -k')
        [[ $4 == 0 ]] || return 1
        printf '%s\n' 'PM: suspend entry (s2idle)' 'PM: suspend exit' 'ACPI BIOS Error GPP4 private-host'
        ;;
    'journalctl -b')
        printf '%s\n' 'Lid closed.' 'suspend requested from client PID 1 (upowerd) private-host'
        ;;
    'powerprofilesctl get') echo performance ;;
    'busctl --system')
        if [[ ${!#} == ChargeCycles ]]; then echo 'i -1'; else echo 's "ignore"'; fi
        ;;
    *) return 1 ;;
    esac
}

bat=$sys/class/power_supply/BAT0
put "$sys/class/dmi/id/board_name" private-host
put "$bat/status" Charging
put "$bat/energy_full" 66720000
put "$bat/energy_full_design" 73000000
put "$bat/power_now" 31000000
put "$bat/cycle_count" 0
put "$sys/power/suspend_stats/fail" 2
put "$sys/power/mem_sleep" 'freeze [s2idle]'
put "$proc/acpi/button/lid/LID/state" 'state:      open'
reader=$sys/bus/pci/devices/0000:ab:00.0
put "$reader/firmware_node/path" '\_SB_.PCI0.GPP4.CADR'
put "$reader/vendor" 0x17a0
put "$reader/device" 0x9755
put "$sys/class/drm/card7-eDP-1/status" connected
put "$proc/asound/pcm" $'02-02: SmartAmp : playback 1\n03-04: acp-dmic-codec : capture 1'
fixture_links='px13_mic_capture:input_FL
  |<- alsa_input.private-host-amd_sdw.HiFi__Mic__source:capture_FL
px13_mic_capture:input_FR
  |<- alsa_input.private-host-amd_sdw.HiFi__Headset__source:capture_FR'
report=$(main)
[[ $report != *private-host* && $report != *'Instantaneous discharge:'* ]]
expect_line "$report" 'Full/design: 66.72/73.00 Wh (91.4% reported)'
expect_line "$report" 'cycles: unknown'
expect_line "$report" 'GPP4 child: GL9755 SD controller'
expect_line "$report" 'Speaker 2 + mic 4: not found'
expect_line "$report" 'CHECK missing or wrong link'
expect_line "$report" 'eDP: connected ?'
expect_line "$report" 'Mode: s2idle | current boot success: ? | fail: 2'
expect_line "$report" 'ACPI lid now: open'
expect_line "$report" 'lid close=1 open=0 UPower requests=1 suspend finished=0'
expect_line "$report" 'Boot 0: entry=1 exit=1 GPP4=1'
expect_line "$report" 'Boot -1: no matching events or journal unavailable'

fixture_links=${fixture_links/Headset/Mic}
put "$proc/asound/pcm" $'02-02: SmartAmp : playback 1\n02-04: acp-dmic-codec : capture 1'
put "$bat/status" Discharging
put "$bat/energy_full_design" 0
for area in audio battery display suspend; do
    report=$(main "$area")
    [[ $report != *private-host* && $(grep -c '^\[' <<<"$report") == 1 ]]
    case $area in
    audio)
        expect_line "$report" 'Speaker 2 + mic 4: present'
        expect_line "$report" 'stereo linked'
        ;;
    battery)
        expect_line "$report" 'Full/design: ?'
        expect_line "$report" 'Instantaneous discharge: 31.00 W'
        ;;
    display) expect_line "$report" 'AMDGPU dcdebugmask: ?' ;;
    suspend) expect_line "$report" 'HandleLidSwitchExternalPower: ignore' ;;
    esac
done
echo 'PASS: diagnostic routing, charge direction, absent evidence and privacy'
