# Draft for Linux sound maintainers — not submitted

**Subject:** [BUG] ASoC: TAS2783 SoundWire: -EBUSY register reads during alsactl store can appear as valid zero speaker levels

## Environment

ASUS ProArt PX13 HN7306EA, BIOS 310, AMD SoundWire, two TI TAS2783
devices, RT721 headset codec and ACP DMIC. Observed on CachyOS
7.4.0-6-cachyos with alsa-utils 1.2.16 and alsa-lib 1.2.16.1.
The card-specific UCM profile toggles DAPM switches but has no hardware
mixer mapping. A local rule keeps RT721 awake, not TAS2783.
This is a downstream observation, not a confirmed vanilla-kernel reproducer.

## Observed once

The ALSA service runs `alsactl store` on stop. Relative times from the
previous boot journal, with machine identifiers removed:

| Time from service stopping | Event |
| --- | --- |
| 0 ms | systemd stopping Save/Restore Sound Card State |
| 40.094 ms | first amp, `soc_component_read_no_lock`, -16, `0x00800003` |
| 40.708 ms | first amp, same error, `0x0080001a` |
| 40.920 ms | second amp, same error, `0x00800003` |
| 41.134 ms | second amp, same error, `0x0080001a` |
| 50.466 ms | service deactivated successfully |

These were the only four matching read errors visible for that boot.
The state file's modification time matched that second. Systemd ignores the
vendor stop command's exit code, so the unit result is not proof that every
control was read. The logs don't identify the calling task for each read.

After boot both saved `Speaker Volume` values and both live values were
0 (−100 dB); the live `Amp Volume` values were 20. Both speakers were
silent despite a nonzero sink signal, advancing PCM 2, and four enabled
speaker switches. Restoring just the two known working digital levels with
desktop volume reduced restored audible stereo. No amp gain was increased.

## Candidate mechanism

In [v7.4 TAS2783](https://github.com/torvalds/linux/blob/v7.4/sound/soc/codecs/tas2783-sdw.c)
the volume callbacks use `snd_soc_get_volsw`. Runtime suspend sets
cache-only mode. Firmware download and reattachment can drop cached entries.
[`_regmap_read`](https://github.com/torvalds/linux/blob/v7.4/drivers/base/regmap/regmap.c)
returns `-EBUSY` on a cache miss in cache-only mode. We have no direct
trace of the cache or PM state at the failed save.

[`soc_component_read_no_lock`](https://github.com/torvalds/linux/blob/v7.4/sound/soc/soc-component.c)
can return an error through an unsigned value. In
[`soc_get_volsw`](https://github.com/torvalds/linux/blob/v7.4/sound/soc/soc-ops.c),
`(-16 & 255) = 240`, clamped to 200, then inverted to 0. The amp field
gives `((-16U >> 1) & 31) = 24`, clamped to 20. The getter returns
success. These are predictions from code, not a trace of that shutdown.

## Negative control and suggested investigation

On the next boot, named `amixer -D hw:amdsoundwire cget` reads returned
20/200 per amp during playback and again with PCM closed and both devices
runtime-suspended. No fresh read errors occurred. Idle alone did not
reproduce this. The earlier affected boot had multiple system sleeps.

On a test system, compare first reads after reattachment against warmed
cache reads, active vs runtime-suspended. For an isolated capture, use
`alsactl -f "$private_dir/state" store amdsoundwire` in a fresh private
directory, not the boot state file. Correlate register errors with runtime
PM and the control ioctl return. Do not post the full state file.

Could the TAS2783 getters take a balanced runtime PM reference and
propagate register read errors rather than converting them to levels?
Expected: valid cached or hardware readings, or an explicit error.
Check intentional zero levels, nonzero asymmetric levels and read failures.
