#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
# Never print arbitrary command output, device names, logs or environment values.
set -eu
export LC_ALL=C
shopt -s nullglob
sys=/sys
proc=/proc
alsa_state=/var/lib/alsa/asound.state

probe() {
    timeout 5 "$@" 2>/dev/null
}

field() {
    local value
    if read -r value 2>/dev/null <"$1" && [[ $value =~ ^($2)$ ]]; then
        printf '%s' "$value"
    else
        printf '?'
    fi
}

number() {
    field "$1" '[0-9]{1,15}'
}

version() {
    local line
    line=$(probe pacman -Q "$1") || line=
    if [[ $line == "$1 "* && ${line#* } =~ ^[0-9.:+-]+$ ]]; then
        printf '%s' "${line#* }"
    else
        printf '?'
    fi
}

header() {
    local kernel
    kernel=$(probe uname -r) || kernel=
    [[ $kernel =~ ^[0-9.]+(-[0-9]+)?(-cachyos(-lts)?|-arch[0-9]+-[0-9]+)?$ ]] || kernel='?'
    printf 'PX13 report (? = unavailable/unrecognized)\nBoard: %s | BIOS: %s | kernel: %s | compat: %s\n' \
        "$(field "$sys/class/dmi/id/board_name" 'HN7306EAC?')" \
        "$(field "$sys/class/dmi/id/bios_version" 'HN7306EAC?\.[0-9]+')" \
        "$kernel" "$(version asus-proart-px13-compat)"
}

saved_speaker() {
    local id=$1
    [[ -r $alsa_state ]] || return 1
    awk -v name="'tas2783-$id Speaker Volume'" '
        /^state\./ {card=($1=="state.amdsoundwire"); match_name=0}
        card && $1 ~ /^control\.[0-9]+$/ {match_name=0; mixer=0}
        card && $1=="iface" {mixer=($2=="MIXER")}
        card && $1=="name" {sub(/^[[:space:]]*name[[:space:]]+/, ""); match_name=($0==name)}
        card && mixer && match_name && $1=="value" {
            n++; v=$2; valid=(NF==2 && v ~ /^(0|[1-9][0-9]?[0-9]?)$/ && v+0<=200)
        }
        END {if (n!=1 || !valid) exit 1; print v}' "$alsa_state"
}

live_speaker() {
    local result
    result=$(probe amixer -D hw:amdsoundwire cget "name=tas2783-$1 Speaker Volume") || return 1
    awk '/type=INTEGER,.*values=1,min=0,max=200,/ {range=1}
        /^  : values=(0|[1-9][0-9]?[0-9]?)$/ {n++; sub(/^  : values=/,""); v=$0}
        END {if (!range || n!=1 || v+0>200) exit 1; print v}' <<<"$result"
}

speaker_report() {
    local active=$1 id saved live log
    printf 'TAS2783 runtime active: %s (live levels sampled only with both active)\n' "$active"
    for id in 1 2; do
        saved=$(saved_speaker "$id") || saved='?'
        live='?'
        if [[ $active == 2 ]]; then
            live=$(live_speaker "$id") || live='?'
        fi
        printf 'Speaker %s: live=%s saved=%s (raw 0..200)' "$id" "$live" "$saved"
        if [[ $live == 0 ]]; then printf ' CHECK live minimum'; fi
        if [[ $saved == 0 ]]; then printf ' CHECK saved minimum'; fi
        if [[ $live != '?' && $saved != '?' && $live != "$saved" ]]; then printf ' MISMATCH'; fi
        printf '\n'
    done
    # No -n: journalctl reverses grep results with a line limit.
    if log=$(probe journalctl -b -1 --no-pager -q -o cat \
        -g 'Stopping Save/Restore Sound Card State|Stopped Save/Restore Sound Card State|tas2783.*ASoC error' \
        _TRANSPORT=kernel + _PID=1); then
        awk '/^Stopping Save\/Restore Sound Card State/ {saving=1; amp=spk=complete=0}
            saving && /slave-tas2783 .*ASoC error \(-16\).*soc_component_read_no_lock/ {
                if (/0x00800003/) amp++
                if (/0x0080001[aA]/) spk++
            }
            saving && /^Stopped Save\/Restore Sound Card State/ {saving=0; complete=1}
            END {
                if (complete) printf "Previous ALSA stop: EBUSY reads amp=%d speaker=%d%s\n",amp,spk,(amp+spk?" CHECK":"")
                else print "Previous ALSA stop: ? (incomplete or absent)"
            }' <<<"$log"
    else
        echo 'Previous ALSA stop: ? (no visible records)'
    fi
}

audio() {
    local d drivers=0 attached=0 active=0 rt='?' control='?' runtime='?' pcm='?' native='?' files sink source links
    for d in "$sys"/bus/soundwire/devices/sdw:*; do
        case $(readlink "$d/driver" 2>/dev/null || :) in
        */slave-tas2783)
            ((drivers += 1))
            if [[ $(field "$d/status" Attached) == Attached ]]; then
                ((attached += 1))
                if [[ $(field "$d/power/runtime_status" active) == active ]]; then ((active += 1)); fi
            fi
            ;;
        */rt721-sdca)
            rt=$(field "$d/status" 'Attached|Unattached')
            control=$(field "$d/power/control" 'auto|on')
            runtime=$(field "$d/power/runtime_status" 'active|suspended')
            ;;
        esac
    done
    if [[ -r $proc/asound/pcm ]]; then
        pcm='not found'
        if awk -F'[-:]' '/-02: .*SmartAmp.*playback/ {s[$1]=1}
            /-04: acp-dmic-codec.*capture/ {m[$1]=1}
            END {for (id in s) if (m[id]) exit 0; exit 1}' "$proc/asound/pcm"; then
            pcm='present'
        fi
    fi
    if files=$(probe pacman -Qlq alsa-ucm-conf); then
        native='not both listed'
        if [[ $files == */sof-soundwire/tas2783.conf* && $files == */codecs/tas2783/init.conf* ]]; then
            native='both listed; test stock separately'
        fi
    fi
    printf '\n[Audio]\nalsa-lib: %s | UCM: %s | distribution TAS2783 files: %s\n' \
        "$(version alsa-lib)" "$(version alsa-ucm-conf)" "$native"
    printf 'TI firmware package: %s | PipeWire: %s | WirePlumber: %s\n' \
        "$(version linux-firmware-ti)" "$(version pipewire)" "$(version wireplumber)"
    printf 'TAS2783 bound/attached: %d/%d | RT721: %s policy=%s runtime=%s\nSpeaker 2 + mic 4: %s\n' \
        "$drivers" "$attached" "$rt" "$control" "$runtime" "$pcm"
    speaker_report "$active"
    if ! probe systemctl --user is-active --quiet pipewire.service; then
        echo 'PipeWire routes: ? (service inactive or inaccessible)'
        return
    fi
    sink=
    source=
    if probe systemctl --user is-active --quiet pipewire-pulse.service; then
        sink=$(probe pactl get-default-sink) || sink=
        source=$(probe pactl get-default-source) || source=
    fi
    case $sink in
    alsa_output.*-amd_sdw.HiFi__Speaker__sink) sink='HiFi speakers' ;;
    '') sink='?' ;;
    *) sink=other ;;
    esac
    case $source in
    px13_mic) ;;
    alsa_input.*-amd_sdw.HiFi__Mic__source) source='digital mic' ;;
    echo-cancel-source) source='echo cancel; check input' ;;
    '') source='?' ;;
    *) source=other ;;
    esac
    printf 'Default output: %s | input: %s\n' "$sink" "$source"
    if [[ $source == px13_mic ]]; then
        if links=$(probe pw-link -l); then
            awk '/^[^[:space:]]/ {port=$0}
                /[|]<- alsa_input\..*-amd_sdw\.HiFi__Mic__source:capture_FL$/ && port=="px13_mic_capture:input_FL" {l=1}
                /[|]<- alsa_input\..*-amd_sdw\.HiFi__Mic__source:capture_FR$/ && port=="px13_mic_capture:input_FR" {r=1}
                END {print "Digital mic -> filter:", (l && r ? "stereo linked" : "CHECK missing or wrong link")}' <<<"$links"
        else
            echo 'Digital mic -> filter: ?'
        fi
    fi
}

battery() {
    local b=$sys/class/power_supply/BAT0 status full design rate cycles profile aware upower
    status=$(field "$b/status" 'Charging|Discharging|Not charging|Full')
    full=$(number "$b/energy_full")
    design=$(number "$b/energy_full_design")
    rate=$(number "$b/power_now")
    cycles=$(number "$b/cycle_count")
    [[ $cycles != 0 ]] || cycles='0 (possibly unavailable)'
    upower=$(probe busctl --system --auto-start=no get-property org.freedesktop.UPower \
        /org/freedesktop/UPower/devices/battery_BAT0 org.freedesktop.UPower.Device ChargeCycles) || upower=
    if [[ $cycles == '0 (possibly unavailable)' && $upower == 'i -1' ]]; then
        cycles='unknown (sysfs zero, UPower unavailable count)'
    fi
    printf '\n[Battery]\nAC0 online: %s | BAT0: %s | charge: %s%% | charge limit: %s%% | cycles: %s\n' \
        "$(field "$sys/class/power_supply/AC0/online" '0|1')" "$status" "$(number "$b/capacity")" \
        "$(number "$b/charge_control_end_threshold")" "$cycles"
    awk -v f="$full" -v d="$design" -v p="$rate" -v s="$status" 'BEGIN {
        if (d+0>0 && f+0>0) printf "Full/design: %.2f/%.2f Wh (%.1f%% reported)\n", f/1e6,d/1e6,100*f/d
        else print "Full/design: ?"
        if (s=="Discharging" && p!="?") printf "Instantaneous discharge: %.2f W (not an idle average)\n",p/1e6
        else print "Discharge: ? (requires battery operation and power_now)"
    }'
    profile=
    aware=
    if probe systemctl is-active --quiet power-profiles-daemon.service; then
        profile=$(probe powerprofilesctl get) || profile=
        aware=$(probe powerprofilesctl query-battery-aware) || aware=
    fi
    [[ $profile =~ ^(performance|balanced|power-saver)$ ]] || profile='?'
    case $aware in
    *': True') aware=yes ;;
    *': False') aware=no ;;
    *) aware='?' ;;
    esac
    printf 'Profile: %s | battery-aware: %s | platform: %s | CPU0 EPP: %s\n' \
        "$profile" "$aware" "$(field "$sys/firmware/acpi/platform_profile" 'quiet|balanced|performance|low-power')" \
        "$(field "$sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference" 'performance|balance_performance|balance_power|power|default')"
}

display_panel() {
    local panel gpu found=no mask
    mask=$(number "$sys/module/amdgpu/parameters/dcdebugmask")
    printf '\n[Display]\nAMDGPU dcdebugmask: %s\n' "$mask"
    for panel in "$sys"/class/drm/card*-eDP-*; do
        found=yes
        case $(readlink "${panel%-eDP-*}/device/driver" 2>/dev/null || :) in
        */amdgpu) gpu=amdgpu ;;
        '') gpu='?' ;;
        *) gpu=other ;;
        esac
        printf 'eDP: %s %s | DPMS: %s | driver: %s\n' \
            "$(field "$panel/status" 'connected|disconnected|unknown')" \
            "$(field "$panel/enabled" 'enabled|disabled')" "$(field "$panel/dpms" 'On|Off|Standby|Suspend')" "$gpu"
    done
    [[ $found == yes ]] || echo 'eDP: ?'
}

sleep_report() {
    local stats=$sys/power/suspend_stats mode key value boot log dev path lid='?'
    mode=$(awk 'match($0,/\[(s2idle|shallow|deep)\]/){print substr($0,RSTART+1,RLENGTH-2)}' \
        "$sys/power/mem_sleep" 2>/dev/null) || mode=
    printf '\n[Suspend]\nMode: %s | current boot success: %s | fail: %s\n' \
        "${mode:-?}" "$(number "$stats/success")" "$(number "$stats/fail")"
    for path in "$proc"/acpi/button/lid/*/state; do
        if read -r key value 2>/dev/null <"$path" && [[ $key == state: && $value =~ ^(open|closed)$ ]]; then
            lid=$value
            break
        fi
    done
    printf 'ACPI lid now: %s\n' "$lid"
    for key in HandleLidSwitch HandleLidSwitchExternalPower HandleLidSwitchDocked; do
        value=$(probe busctl --system --auto-start=no get-property org.freedesktop.login1 \
            /org/freedesktop/login1 org.freedesktop.login1.Manager "$key") || value=
        if [[ $value =~ ^s\ \"(suspend|ignore|hibernate|lock|poweroff|suspend-then-hibernate|hybrid-sleep)\"$ ]]; then
            printf '%s: %s\n' "$key" "${BASH_REMATCH[1]}"
        else
            printf '%s: ?\n' "$key"
        fi
    done
    for dev in "$sys"/bus/pci/devices/*; do
        if read -r path 2>/dev/null <"$dev/firmware_node/path" &&
            [[ $path == *'.PCI0.GPP4.CADR' ]] &&
            [[ $(field "$dev/vendor" 0x17a0) == 0x17a0 && $(field "$dev/device" 0x9755) == 0x9755 ]]; then
            printf 'GPP4 child: GL9755 SD controller | runtime: %s\n' \
                "$(field "$dev/power/runtime_status" 'active|suspended')"
        fi
    done
    echo 'Visible kernel events (last 100 matches per boot; exit does not prove panel wake):'
    for boot in 0 -1 -2; do
        if log=$(probe journalctl -k -b "$boot" --no-pager -q -o cat -n 100 \
            -g 'PM: suspend (entry|exit)|ACPI BIOS Error.*GPP4|amdgpu.*(timed out|timeout|failed|reset)|PM:.*failed'); then
            awk -v b="$boot" '/PM: suspend entry/{e++} /PM: suspend exit/{x++}
                /ACPI BIOS Error.*GPP4/{a++} /amdgpu/{g++} /PM:.*failed/{f++}
                END {printf "Boot %s: entry=%d exit=%d GPP4=%d GPU matches=%d PM failures=%d\n", b,e,x,a,g,f}' <<<"$log"
        else
            printf 'Boot %s: no matching events or journal unavailable\n' "$boot"
        fi
        if log=$(probe journalctl -b "$boot" -u systemd-logind.service --no-pager -q -o cat -n 100 \
            -g 'Lid closed|Lid opened|suspend requested from client|Operation .suspend. finished'); then
            awk -v b="$boot" '/Lid closed/{c++} /Lid opened/{o++}
                /suspend requested from client.*upowerd/{u++} /Operation .suspend. finished/{r++}
                END {printf "Boot %s logind: lid close=%d open=%d UPower requests=%d suspend finished=%d\n", b,c,o,u,r}' <<<"$log"
        else
            printf 'Boot %s logind: no matching events or journal unavailable\n' "$boot"
        fi
    done
}

main() {
    header
    case ${1:-all} in
    all)
        audio
        battery
        display_panel
        sleep_report
        ;;
    audio) audio ;;
    battery) battery ;;
    display) display_panel ;;
    suspend) sleep_report ;;
    *)
        echo 'Usage: bash scripts/doctor.sh [audio|battery|display|suspend]' >&2
        return 2
        ;;
    esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
