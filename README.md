# ASUS ProArt PX13 on Linux

For the **HN7306EA (Strix Halo)** with two TAS2783 SoundWire amps, an RT721
headset codec and an ACP digital microphone. This is a community workaround,
not an ASUS driver. [Read the troubleshooting story](ARTICLE.md).

[Kernel and ALSA matrix](docs/compatibility.md) ·
[Suspend and battery protocol](docs/power-tests.md) ·
[Release checks](#release-checks)

## Read-only diagnostics

Run `bash scripts/doctor.sh` from this checkout. No installation or root
access is needed. With the optional mise setup below, use `mise run doctor`
or a focused report:

| Task | What it observes |
| --- | --- |
| `mise run doctor:audio` | SoundWire, live vs saved speaker levels, previous ALSA stop errors, PCM devices, routes and mic links |
| `mise run doctor:battery` | BAT0 full/design estimate, AC0 state, discharge snapshot, power profile and CPU preference |
| `mise run doctor:display` | Internal eDP state, driver and AMDGPU debug mask |
| `mise run doctor:suspend` | Sleep mode, counters, logind lid policy, GL9755 mapping if detected and bounded kernel event counts |

Without mise, pass `audio`, `battery`, `display` or `suspend` to the Bash
script. It uses sysfs, procfs and installed tools (`pacman`, `systemctl`,
`powerprofilesctl`, `busctl`, `pactl`, `pw-link`, `amixer`, `journalctl`). Missing
interfaces yield `?` or a limited report. Check from your desktop session.
No audio streams are opened, profiles selected, services restarted or
sleep tests initiated. An exit code of zero means the report ran, not that
the hardware passed. Attachment counts describe visible driver bindings.

For issues, review the output first. The script reports recognized model
and version fields, measurements, route categories and counts rather than
hostnames, device addresses, application names or journal text. It doesn't
upload anything. Omit any sections you don't wish to share. A single report
can't establish battery wear, physical sound, a failed wake or its cause.

**Audio meters moving but speakers silent?** See the [diagnostic and
recovery guide](docs/speaker-recovery.md). Recovery and the experimental
shutdown guard are separate from Doctor. Neither runs automatically.

| Component | Installed by `asus-proart-px13-compat` 1.1.0 | Evidence |
| --- | --- | --- |
| [ALSA routing](ucm/) | Active for the two card names below | Speakers audible on EA |
| [Mic high-pass filter](examples/60-px13-mic.conf) | Example only | Voice test passed on EA |
| [RT721 runtime power](examples/rt721-sdw-no-autosuspend.rules) | Example only | Setting observed; benefit not isolated |
| [AMDGPU panel self refresh](examples/amdgpu-psr.conf) | Example only | Setting observed; wake fix not proven |

**Upgrading from local 1.0.0?** That build installed the RT721 and AMDGPU
files under `/usr/lib`. A normal upgrade removes those active files. Before
upgrading, review [the migration notes](MIGRATION.md) if you rely on either.

**Try stock ALSA first.** [Upstream has a TAS2783 profile](https://git.alsa-project.org/?p=alsa-ucm-conf.git;a=blob;f=ucm2/sof-soundwire/tas2783.conf;hb=HEAD).
If your distribution ships it and HiFi works, skip this package. An installed
override takes priority over newer defaults. Don't assume a PX13 with a
different board name, particularly HN7306WV, uses the same wiring.

## Is this the right fix?

```sh
head /sys/class/dmi/id/board_name /proc/asound/cards /proc/asound/pcm
pacman -Q alsa-lib alsa-ucm-conf
pacman -Qlq alsa-ucm-conf | awk '/tas2783/'
wpctl status
```

Look for `amd-soundwire`, `SmartAmp` playback device 2 and `acp-dmic-codec`
capture device 4. If the card or PCMs are missing, investigate kernel and
firmware support first. This package can't create them.

## Build on Arch or CachyOS

No AUR account is needed. The [Arch recipe](packaging/arch/PKGBUILD) is on
`main`, not in the original `v1.1.0` source tag. It downloads the tagged
files and checks their SHA-256 digests. With Git and `base-devel` installed:

```sh
git clone --depth 1 https://github.com/kazuma-desu/asus-proart-px13-linux.git
cd asus-proart-px13-linux/packaging/arch
```

Review `PKGBUILD` and the [migration notes](MIGRATION.md) before building.
As a regular user, run:

```sh
makepkg --check --cleanbuild
```

Review the transaction before installing the resulting `asus-proart-px13-compat`
package with pacman. Keep a copy
of any previous package and overrides. The recipe conflicts with
`asus-proart-px13-quirks` and `asus-proart-px13-ucm`: replacing either
also removes its unrelated settings. Review those separately before proceeding.
Never force file overwrites or bypass dependencies.

Alternatively, the complete routing change is two files. The package places
[`PX13.conf`](ucm/PX13.conf) under `ucm2/conf.d/amd-soundwire/` using the
card's exact long name plus `.conf`, and [`Speaker.conf`](ucm/Speaker.conf)
at `ucm2/sof-soundwire/px13-hn7306ea.conf`. The EA name links to the EAC
name. Only the EA was tested on physical hardware.

Back up and disable any rule forcing Pro Audio on this card. After logging
out and back in, select HiFi, the internal speakers and the digital mic.
Start at low volume. Test left/right, mute, a voice recording, headset
switching, reboot and suspend separately. The optional [mic filter](examples/60-px13-mic.conf)
is not installed automatically; see [when to use it](ARTICLE.md#the-microphone).

To roll back, remove `asus-proart-px13-compat` with pacman and log out and back
in. Restore a previous package only if its dependencies still resolve.
Remove any manually added mic filter separately. No kernel removal is needed.

## Evidence and limits

The same two UCM files produced audible playback on one HN7306EA running
CachyOS 7.4.0-6 and ALSA 1.2.16.1 with a local compatibility package.
It also had an RT721 power rule and an AMD display setting. Neither is enabled
by the public package. This release hasn't been tested through reboot or suspend.
This override relies on ALSA's `codec_default` merge point, not a stable API.

## Tests

Mise is **optional**. The runtime package has no mise dependency. To use the
developer tasks on Linux x86-64, review `mise.toml` and `mise.lock` before
trusting the checkout. From the repository root:

```sh
mise trust
mise install --locked
mise tasks
mise run ci
```

| Task | Purpose |
| --- | --- |
| `mise run lint` | ShellCheck, actionlint and shfmt using locked tools |
| `mise run test` | Local checkout build and portable tests |
| `mise run ci` | Lint and test together |
| `mise run test:hardware` | Read-only staged ALSA tests on a PX13 |
| `mise run check:metadata` | Compare `.SRCINFO` with `makepkg --printsrcinfo` |
| `mise run build` | Build the recipe from tagged sources in `packaging/arch` without installing |
| `mise run upstream` | Compare [upstream ALSA files](docs/compatibility.md#when-to-retire-the-overlay) with the reviewed baseline |
| `mise run release:check` | Verify remote sources and source/binary packages; requires `namcap` |

On Arch with `base-devel`, `alsa-lib`, `alsa-ucm-conf`, `pipewire` and `jq`,
run `bash tests/ci.sh` as an unprivileged user from the source tree. Review
the PKGBUILD first: the test builds it in a temporary directory. It checks
the speaker switch pairs with libasound, parses the PipeWire mic filter,
exercises the guard, checks `.SRCINFO` and source hashes, then verifies the
built archive. It uses checkout files rather than downloading a release.

GitHub Actions runs mise lint and the portable suite on pull requests and
pushes to `main`. The package build runs as an unprivileged user in Arch.
It does not access a sound card, install the built package or test wake behavior.

On the actual PX13, with GCC, pkg-config, Python 3, pacman and ALSA development
files installed, run these from the source tree:

```sh
bash tests/validate.sh ucm
bash tests/validate.sh archive /absolute/path/to/package.pkg.tar.zst
```

The first test stages distribution UCM files and queries real libasound with
read-only controls. It checks both names, missing speaker controls and a
broken merge point. It does not run sequences or play audio. The second
compares package paths, modes, metadata and bytes with this tree.

## Release checks

1. Update `pkgver`, `pkgrel`, source hashes and `.SRCINFO` together. Keep
   the Arch recipe, metadata and packaging license under `packaging/arch/`.
   Run `mise run ci` before tagging. This uses local files so a new tag
   doesn't need to exist yet.
2. After pushing a `v<version>` tag, CI automatically requires the tag to
   match `pkgver`, downloads the actual tagged inputs into an empty cache,
   checks their hashes, builds and compares the installed payload with the
   checkout, runs `namcap` and inspects `makepkg --source` contents.
   Review warnings even if no errors were found. `namcap` 3.6.0 flags both
   ALSA dependencies as potentially unused for this data-only package.
   Keep the tested parser floor and the UCM data that the wrapper includes.
3. For a rehearsal, use **Actions → CI → Run workflow** on `main` or run
   `RELEASE_TAG=v1.1.0 mise run release:check` for the current release.
   Without a tag override the manual check uses the recipe's `pkgver`.
   `bash tests/ci.sh --release` is equivalent. A release check requires
   network access and a published source tag. Keep existing tags immutable.
4. Before any future AUR submission, review the diff and the public maintainer
   identity. Only the contents of `packaging/arch/` belong in the AUR Git
   repository, never build outputs. **No workflow publishes or installs
   the package.** A passing build is not evidence of physical hardware support.

CC0-1.0 for the project; the [Arch packaging](packaging/arch/LICENSE) is
0BSD. No kernel, firmware or thermal overrides are included.
