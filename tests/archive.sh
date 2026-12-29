#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
set -euo pipefail
cd "$(dirname "$0")/.."
pkg=${1:?expected an absolute package path}
base=usr/share/alsa/ucm2
conf=$base/conf.d/amd-soundwire
ea=ASUSTeKCOMPUTERINC.-ProArtPX13HN7306EA-1.0-HN7306EA.conf
eac=ASUSTeKCOMPUTERINC.-ProArtPX13HN7306EAC-1.0-HN7306EAC.conf
speaker=$base/sof-soundwire/px13-hn7306ea.conf
license=usr/share/licenses/asus-proart-px13-compat/LICENSE
docs=usr/share/doc/asus-proart-px13-compat
examples=(MIGRATION.md examples/{60-px13-mic.conf,amdgpu-psr.conf,rt721-sdw-no-autosuspend.rules})
expected=$(printf '%s\n' .BUILDINFO .MTREE .PKGINFO "$conf/$ea" "$conf/$eac" "$speaker" "$license" "${examples[@]/#/$docs/}" | sort)
actual=$(bsdtar -tf "$pkg" | awk '!/\/$/' | sort)
diff -u <(printf '%s\n' "$expected") <(printf '%s\n' "$actual")
bsdtar -tvf "$pkg" "$conf/$ea" | grep -F -- " $conf/$ea -> $eac" | grep '^lrwxrwxrwx '
for entry in "$conf/$eac" "$speaker" "$license" "${examples[@]/#/$docs/}"; do
    bsdtar -tvf "$pkg" "$entry" | grep '^-rw-r--r-- '
done
bsdtar -xOf "$pkg" "$conf/$eac" | cmp - ucm/PX13.conf
bsdtar -xOf "$pkg" "$speaker" | cmp - ucm/Speaker.conf
bsdtar -xOf "$pkg" "$license" | cmp - LICENSE
for entry in "${examples[@]}"; do
    bsdtar -xOf "$pkg" "$docs/$entry" | cmp - "$entry"
done
metadata=$(bsdtar -xOf "$pkg" .PKGINFO)
for line in 'pkgname = asus-proart-px13-compat' 'arch = any' 'license = CC0-1.0' \
    'conflict = asus-proart-px13-quirks' 'conflict = asus-proart-px13-ucm'; do
    grep -Fxq "$line" <<<"$metadata"
done
diff -u <(printf '%s\n' 'depend = alsa-lib>=1.2.16.1' 'depend = alsa-ucm-conf>=1.2.16.1') \
    <(awk '/^(depend|provides|replaces|optdepend) = /' <<<"$metadata")
echo 'PASS: only UCM active; examples, aliases, modes, metadata and source bytes verified'
