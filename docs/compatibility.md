# PX13 compatibility matrix

Scope: ASUS ProArt PX13 **HN7306EA**, Strix Halo, two TAS2783 amps, RT721
and ACP DMIC. No results here apply to the HN7306WV. The HN7306EAC name is
exercised by substituting the card name in parser tests, not by testing a second laptop.

| Date | Kernel | alsa-lib | alsa-ucm-conf / data | Configuration | Observed result |
| --- | --- | --- | --- | --- | --- |
| 2026-12-29 | 7.4.0-6-cachyos | 1.2.16.1 | 1.2.16.1 | Old quirks, forced Pro Audio, echo cancellation | **Failed:** HiFi unavailable; virtual mic linked to headset |
| 2026-12-29 | 7.4.0-6-cachyos | 1.2.16.1 | 1.2.16.1 | Local 1.0.0, HiFi, separate 80 Hz mic filter | **Hardware:** audible tones and user-confirmed voice capture on EA, BIOS 310 |
| 2026-12-29 | 7.4.0-6-cachyos | 1.2.16.1 | 1.2.16.1 | Distribution-owned UCM only | **Parser failed:** missing `sof-soundwire/tas2783.conf` (exit 3) |
| 2026-12-29 | 7.4.0-6-cachyos | 1.2.16.1 | `f7e6eb5` | Unmodified upstream UCM, actual EA card | **Parser only:** HiFi devices and PCM 2/4 resolved without the overlay |
| 2026-12-29 | 7.4.0-6-cachyos | 1.2.16.1 | [f7e6eb5](https://github.com/alsa-project/alsa-ucm-conf/commit/f7e6eb59e87032d56baf29d297284bb141c8b0ca) | Staged data plus project UCM | **Parser only:** EA/EAC, real and missing switches passed |
| 2026-11-12 | 7.3.3-1-cachyos | 1.2.16.1 | 1.2.16.1 and [d260eed](https://github.com/alsa-project/alsa-ucm-conf/commit/d260eedd1900dbf3b477047e048d5382a5f50e24) | Staged data plus project UCM | **Parser only:** both card names and switch cases passed |
| 2026-12-29 | 6.18.69-1-cachyos-lts | — | — | Installed fallback | **Untested:** no verified boot or audio result |

The first two rows changed multiple settings. They don't isolate a single
cause. The working setup also had both power workarounds active. The public
1.1.0 package uses the same UCM files but does not activate those workarounds.
No row establishes reliable resume, headset switching, battery life or a
minimum kernel version. The ALSA dependency floor is a tested baseline,
not a promise about later versions.

## Adding evidence

Record `uname -r`, `pacman -Q alsa-lib alsa-ucm-conf`, model, BIOS, package
version, active overrides, PipeWire/WirePlumber versions and whether UCM data
was staged. Use separate rows for stock vs override. Record observations for
speaker left/right, mute, voice intelligibility, headset insertion/removal,
cold boot and [resume trials](power-tests.md). Mark skipped checks untested.
Do not publish raw machine logs, serials or recordings.

## When to retire the overlay

`mise run upstream` (or `bash tests/upstream.sh`) compares five Git blob IDs
with the reviewed `f7e6eb5` snapshot. A separate weekly GitHub Actions job
reports drift without running upstream code. A changed file is a review
signal, not a hardware failure. Inspect the upstream diff, repeat the
guarded overlay test on reviewed UCM data, and update `tests/upstream.tree`
and the snapshot reference together only after documenting the result.
Untracked upstream files can still affect compatibility.

On the matching machine, `bash tests/validate.sh stock` stages only
`alsa-ucm-conf`-owned files. `bash tests/validate.sh stock /path/to/ucm2`
uses the supplied tree **as-is**; use a reviewed, clean upstream checkout,
not a directory containing local overrides. The stock mode uses the real
card name and allows native mixer mappings. The separate `ucm` mode still
requires the overlay-specific controls, alias checks and negative tests.
Both use the same read-only guard. Neither proves that a stream is audible.

ALSA added [TAS2783 routing](https://github.com/alsa-project/alsa-ucm-conf/commit/182d0122a7d98cfa5f2d42d3cb8e9e1b8697b69a)
and [hardware volume](https://github.com/alsa-project/alsa-ucm-conf/commit/e3760624d3b431b1e6fa37a84016b96e3e0a644c).
Upstream support is not proof that a distribution ships it. Inspect
`pacman -Qlq alsa-ucm-conf` for `sof-soundwire/tas2783.conf` and
`codecs/tas2783/init.conf`. A local file supplied by another package does not count.

1. Keep the previous package and a working boot option. Read the
   [migration notes](../MIGRATION.md) so unrelated power policy stays fixed.
2. On a matching test machine with current distribution packages, test stock
   UCM without the model override. Do not delete package-owned files. Start
   at low volume because the upstream mixer mapping differs.
3. Compare the same checks above with and without the override. Verify HiFi,
   playback PCM 2, capture PCM 4 and physical behavior across boot and wake.
   Restore the previous package if a regression appears.
4. Record results by model and version. Prefer stock for passing combinations;
   retire the overlay only once supported distribution versions no longer
   need it. Reassess the mic filter, RT721 rule and PSR option independently.
