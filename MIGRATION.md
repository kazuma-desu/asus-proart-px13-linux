# Choosing the optional workarounds

Version 1.1.0 installs the examples here:
`/usr/share/doc/asus-proart-px13-compat/examples/`. Nothing loads them from
that directory. Keep a known-good boot entry and a copy of your previous
package. Don't change audio, display and power settings in one experiment.

## Local 1.0.0 → 1.1.0

If you need to preserve the previous settings, first compare the examples
with the files listed below in `/usr/lib`. Before the upgrade, copy only the
settings you want to retain into their corresponding `/etc` directories
with the same names. Never overwrite existing local configuration. Check
for conflicting options in other files. Keep your current mic filter if
it works; the package doesn't edit home directories.

| Previous path | Local override |
| --- | --- |
| `/usr/lib/modprobe.d/amdgpu-psr.conf` | `/etc/modprobe.d/amdgpu-psr.conf` |
| `/usr/lib/udev/rules.d/99-rt721-sdw-no-autosuspend.rules` | `/etc/udev/rules.d/99-rt721-sdw-no-autosuspend.rules` |

Rebuild the initramfs with your distribution's normal tooling if it embeds
modprobe configuration. Check the rebuild before rebooting. After upgrading,
reboot and verify normal startup before any further change. Removing the
package does **not** remove copies you placed in `/etc` or your home directory.

## RT721

The example keeps matching Realtek RT721 SoundWire devices awake at runtime.
It isn't restricted by laptop model. Consider it only for reproducible codec
failures after idle. Compare headset playback and mic capture before and
after the same idle interval. Verify the matching device's `power/control`
in `/sys/bus/soundwire/devices/`. A value of `on` confirms policy, not a fix.

## AMDGPU

The example sets `dcdebugmask=0x10` to disable panel self refresh. It is
a module-wide setting, not a per-panel setting. Don't replace a different
debug mask or try this without a boot recovery path. Compare several
identical lid-close and resume cycles on battery and AC. The observed
value of `/sys/module/amdgpu/parameters/dcdebugmask` was `16` (decimal).

Both settings may increase battery drain. To reverse a test, move only
the newly added override out of its configuration directory, restore any
prior local policy, rebuild the initramfs if applicable and reboot.
