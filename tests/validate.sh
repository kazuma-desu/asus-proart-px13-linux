#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname -- "$here")
usage() {
    printf 'usage: bash tests/validate.sh {ucm|stock} [UCM_ROOT]\n       bash tests/validate.sh archive PACKAGE\n' >&2
    exit 2
}
[[ $# -ge 1 ]] || usage
case $1 in
archive)
    [[ $# == 2 ]] || usage
    exec bash "$here/archive.sh" "$2"
    ;;
ucm | stock)
    [[ $# -le 2 ]] || usage
    ;;
*) usage ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
stage=$tmp/ucm2
mkdir -p "$stage"
if [[ $# == 2 ]]; then
    [[ -f $2/ucm.conf ]] || {
        echo 'UCM_ROOT must contain ucm.conf' >&2
        exit 2
    }
    cp -a -- "$2/." "$stage/"
else
    # Package-owned upstream files only: excludes every old quirks-owned file.
    mapfile -t upstream < <(pacman -Qlq alsa-ucm-conf)
    for file in "${upstream[@]}"; do
        [[ $file == /usr/share/alsa/ucm2/* && ! -d $file ]] || continue
        rel=${file#/usr/share/alsa/ucm2/}
        mkdir -p -- "$stage/$(dirname -- "$rel")"
        cp -a -- "$file" "$stage/$rel"
    done
fi
# shellcheck disable=SC2046
gcc -std=c11 -Wall -Wextra -Werror -rdynamic "$here/ucm-query.c" \
    $(pkg-config --cflags --libs alsa) -ldl -o "$tmp/ucm-query"
"$tmp/ucm-query" --guard-selftest
card=${PX13_TEST_CARD:-hw:amdsoundwire}
if [[ $1 == stock ]]; then
    ALSA_CONFIG_UCM2="$stage" ALSA_CONFIG_UCM="$tmp/no-legacy-ucm" \
        "$tmp/ucm-query" "$card" --stock
    exit 0
fi
# Exclude stale model overrides even from explicitly supplied candidate roots.
conf=conf.d/amd-soundwire
ea=ASUSTeKCOMPUTERINC.-ProArtPX13HN7306EA-1.0-HN7306EA.conf
eac=ASUSTeKCOMPUTERINC.-ProArtPX13HN7306EAC-1.0-HN7306EAC.conf
rm -f -- "$stage/$conf/$ea" "$stage/$conf/$eac"
mkdir -p "$stage/$conf" "$stage/sof-soundwire"
for source in PX13.conf Speaker.conf; do
    [[ -f $root/ucm/$source ]] || {
        echo "candidate missing: ucm/$source" >&2
        exit 2
    }
done
cp -- "$root/ucm/PX13.conf" "$stage/$conf/$eac"
ln -s -- "$eac" "$stage/$conf/$ea"
cp -- "$root/ucm/Speaker.conf" "$stage/sof-soundwire/px13-hn7306ea.conf"
if ! cmp -s -- "$stage/$conf/$eac" "$here/PX13-wrapper.conf"; then
    echo 'candidate master must match the exact two-line lexical wrapper' >&2; exit 1
fi
if grep -En '^[^#]*(PlaybackMixer|MixerElem|[Rr]emap|Channel Playback|Speaker Playback Volume|Amp Playback Switch|Speaker Switch)' \
    "$stage/sof-soundwire/px13-hn7306ea.conf"; then
    echo 'unsupported mixer/remap/channel or legacy control in candidate' >&2; exit 1
fi
run_query() {
    local name=$1 alias=$2 branch=$3 rc=0
    ALSA_CONFIG_UCM2="$stage" ALSA_CONFIG_UCM="$tmp/no-legacy-ucm" \
        "$tmp/ucm-query" "$card" "$alias" "$branch" \
        >"$tmp/$name.stdout" 2>"$tmp/$name.stderr" || rc=$?
    printf '\n[%s] exit=%d\n' "$name" "$rc"
    cat -- "$tmp/$name.stdout"
    cat -- "$tmp/$name.stderr" >&2
    if [[ $rc == 0 && -s $tmp/$name.stderr ]]; then rc=1; fi
    return "$rc"
}
failed=0
for alias in EA EAC; do
    run_query "$alias-real" "$alias" real || failed=1
    run_query "$alias-missing" "$alias" missing || failed=1
done
# The overlay merges into the stock codec_default node. Rename that node only
# in the private staged tree and require actual parser evaluation to fail.
[[ -f $stage/sof-soundwire/sof-soundwire.conf ]] || exit 1
python3 "$here/remove-anchor.py" "$stage/sof-soundwire/sof-soundwire.conf"
anchor_rc=0
run_query missing-anchor EA real || anchor_rc=$?
[[ $anchor_rc == 3 ]] || {
    echo "missing merge anchor must fail parser open (3), got $anchor_rc" >&2
    exit 1
}
[[ $failed == 0 ]] || {
    echo 'FAIL: staged candidate matrix' >&2
    exit 1
}
echo 'PASS: real staged UCM parser matrix; no sequences or PCM calls'
