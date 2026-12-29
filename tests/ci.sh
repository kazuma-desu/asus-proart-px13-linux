#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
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

# Check the candidate files before a release tag exists, not an older download.
cp packaging/arch/PKGBUILD "$tmp/"
cd "$tmp"
makepkg --printsrcinfo > metadata
diff -u "$root/packaging/arch/.SRCINFO" metadata
version=$(awk '$1 == "pkgver" {print $3}' metadata)
prefix="https://raw.githubusercontent.com/kazuma-desu/asus-proart-px13-linux/v$version/"
while read -r key op source; do
    [[ $key == source && $op == = ]] || continue
    name=${source%%::*}
    path=${source#*::"$prefix"}
    [[ $name != */* && $path != "$source" && $path != *..* ]]
    cp "$root/$path" "$name"
done < metadata
export SRCDEST=$tmp PKGDEST=$tmp
makepkg --check --cleanbuild
# Stock Arch may list a separate -debug package even for a data-only build.
package=$(makepkg --packagelist | awk -F/ -v prefix="asus-proart-px13-compat-$version-" 'index($NF, prefix) == 1')
bash "$root/tests/validate.sh" archive "$package"
