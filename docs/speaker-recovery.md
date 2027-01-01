# Silent speakers with a running HiFi stream

Run `mise run doctor:audio` during local speaker playback. `amixer` comes
from `alsa-utils`. Raw 0 is the minimum (−100 dB) on the tested controls,
not proof of a driver failure. `?` is not zero. Doctor skips the two live
reads unless both amps were attached and active at the check. A power
transition during a read is still possible. The state parser recognizes
the ordinary `alsactl store` format, not arbitrary ALSA configuration.
The previous-boot count uses the latest visible, English systemd ALSA stop
window. Even two errors on each register don't prove what wrote the file.

## Explicit recovery only

Do nothing if playback works. For a silent HN7306EA with **both saved
and both live speaker levels zero**, first rule out an intentional mute.
Use only your own earlier, verified raw left and right levels (1–200).
Never guess them. Keep a local stream running on the internal speakers.
Review `scripts/recover-speakers.sh` and `scripts/doctor.sh` first.

```sh
bash scripts/recover-speakers.sh --apply "$KNOWN_LEFT" "$KNOWN_RIGHT"
```

Run as the desktop user. The helper requires the internal HiFi speaker sink,
two active TAS2783s and the exact board. It mutes that sink, sets its
software volume to 20%, then writes and verifies only the two digital controls.
It never unmutes, changes amp gain, or saves ALSA state. A partial failure
may leave one channel changed: keep muted and inspect both readings.
If successful, unmute manually, verify both channels by ear and check
`doctor:audio` again. Only then consider `sudo alsactl store amdsoundwire`
while both amps are active. This saves **all** controls on that card.

## Optional experimental shutdown guard

This is **not** a kernel fix. Normal runtime suspension alone did not reproduce
the failure. The guard tests the cache-only hypothesis by keeping just the
two TAS2783 devices awake for the vendor save operation and restoring any
`auto` policies on exit. It never sets mixer levels. It doesn't guard manual
stores or guarantee a successful read. If either device is missing or not
ready on the EA, the guard skips the **whole** store and reports failure;
changes to other cards since the last save can then be lost. It cannot
protect against abrupt power loss or SIGKILL. No global PM changes.

Only consider this on HN7306EA with a verified working state file. Inspect
`systemctl cat alsa-restore.service`: require the unmodified Arch unit with
one `ExecStop=-/usr/bin/alsactl store` and no existing overrides. Check
that the two installation paths and backup below are unused. Review the
script and drop-in; they run as root. From the trusted repository root:

```sh
sudo cp -an /var/lib/alsa/asound.state /var/lib/alsa/px13-known-good.state
sudo install -Dm755 scripts/guard-alsa-store.sh /usr/local/lib/px13/guard-alsa-store.sh
sudo install -Dm644 examples/90-px13-alsa-store.conf /etc/systemd/system/alsa-restore.service.d/90-px13-alsa-store.conf
sudo systemctl daemon-reload
systemctl show alsa-restore.service -p ExecStop
```

Do not restart the service to test it: that immediately stores and restores
live controls. At the next ordinary shutdown and boot, check `journalctl -b -1
-u alsa-restore.service`, run Doctor during playback and verify actual sound.
Recheck the vendor unit after upgrades. The source release and Arch package
do not install this hook automatically.

To roll back, move only `90-px13-alsa-store.conf` out of the drop-in directory,
run `sudo systemctl daemon-reload` and verify the original `ExecStop` before
removing the helper. Keep the backup private; do not blindly restore a whole
card over an active session. See the [upstream report draft](tas2783-report.md).
