#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Read Git objects only: never check out or execute upstream configuration.
git clone --quiet --bare --depth 1 https://github.com/alsa-project/alsa-ucm-conf.git "$tmp/alsa"
git -C "$tmp/alsa" log -1 --format='ALSA upstream: %H %cs'
git -C "$tmp/alsa" ls-tree HEAD -- ucm2/codecs/tas2783/init.conf \
    ucm2/sof-soundwire/{HiFi,acp-dmic,sof-soundwire,tas2783}.conf >"$tmp/current"
if ! diff -u upstream.tree "$tmp/current"; then
    echo 'Review ALSA changes and the retirement checklist in docs/compatibility.md.' >&2
    exit 1
fi
echo 'PASS: tracked ALSA files match the reviewed snapshot'
