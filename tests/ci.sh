#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
if (($# > 1)) || [[ $# == 1 && $1 != --release ]]; then
    echo 'usage: bash tests/ci.sh [--release]' >&2
    exit 2
fi
cd "$(dirname "$0")/.."
root=$PWD
bash tests/doctor.sh
bash tests/speakers.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

cmp tests/PX13-wrapper.conf ucm/PX13.conf
cc -std=c11 -Wall -Wextra -Werror tests/speaker.c -lasound -o "$tmp/speaker"
"$tmp/speaker"
cc -std=c11 -Wall -Wextra -Werror -rdynamic tests/ucm-query.c -lasound -ldl -o "$tmp/query"
"$tmp/query" --guard-selftest

spa-json-dump examples/60-px13-mic.conf | jq -e '
  ."context.modules"[] | select(.name == "libpipewire-module-filter-chain") | .args |
  (."capture.props" |
    ."node.linger" and ."node.dont-fallback" and ."node.passive" and
    (."target.object" | startswith("alsa_input.") and endswith(".HiFi__Mic__source"))) and
  (."playback.props"."media.class" == "Audio/Source") and
  (."filter.graph".nodes | any(.label == "bq_highpass" and .control.Freq == 80))
' >/dev/null
echo 'PASS: mic waits for digital input, avoids fallback and filters DC'

# Pre-fill the source cache only for checkout tests. Release checks fetch the tag.
cp packaging/arch/PKGBUILD "$tmp/"
cd "$tmp"
makepkg --printsrcinfo >metadata
diff -u "$root/packaging/arch/.SRCINFO" metadata
version=$(awk '$1 == "pkgver" {print $3}' metadata)
if [[ ${1:-} == --release ]]; then
    tag=${RELEASE_TAG-v$version}
    if [[ $tag != "v$version" ]]; then
        echo "Release tag $tag does not match pkgver $version" >&2
        exit 1
    fi
    command -v namcap >/dev/null || {
        echo 'Install namcap for release checks' >&2
        exit 1
    }
    test -s "$root/packaging/arch/LICENSE"
fi
prefix="https://raw.githubusercontent.com/kazuma-desu/asus-proart-px13-linux/v$version/"
while read -r key op source; do
    [[ $key == source && $op == = ]] || continue
    name=${source%%::*}
    path=${source#*::"$prefix"}
    [[ $name != */* && $path != "$source" && $path != *..* ]]
    if [[ ${1:-} != --release ]]; then
        cp "$root/$path" "$name"
    fi
done <metadata
export SRCDEST=$tmp PKGDEST=$tmp SRCPKGDEST=$tmp
makepkg --check --cleanbuild
# Stock Arch may list a separate -debug package even for a data-only build.
package=$(makepkg --packagelist | awk -F/ -v prefix="asus-proart-px13-compat-$version-" 'index($NF, prefix) == 1')
bash "$root/tests/validate.sh" archive "$package"
if [[ ${1:-} == --release ]]; then
    namcap PKGBUILD "$package" |& tee namcap.log
    if grep -q ' E: ' namcap.log; then
        exit 1
    fi
    makepkg --source
    bsdtar -tf ./*.src.tar.* | LC_ALL=C sort | diff -u <(printf '%s\n' \
        asus-proart-px13-compat/{,.SRCINFO,PKGBUILD}) -
    bsdtar -xOf ./*.src.tar.* asus-proart-px13-compat/PKGBUILD | cmp - PKGBUILD
    # makepkg --source adds two comment lines (tool version and build date).
    bsdtar -xOf ./*.src.tar.* asus-proart-px13-compat/.SRCINFO |
        awk 'NR > 2 || !/^# /' | diff -u metadata -
    echo "PASS: $tag downloads, namcap error check and source archive"
fi
