# Getting audio working on the ASUS ProArt PX13 with Linux, and what I kept optional

*kazuma-desu · December 29, 2026*

The most misleading result I got while troubleshooting my ASUS ProArt PX13
was `RUNNING`. Linux had opened the speaker device, its sample counter was
moving, and the test had exited successfully. The test had also sent one
second of zeros. It proved exactly nothing about whether I could hear it.

Here's what eventually made a difference on my **HN7306EA**, the Strix Halo
model, running CachyOS. If you're looking for the files rather than the
story, [start here](README.md).

## Four devices, two wrong assumptions

I had installed a custom PX13 kernel and a collection of workarounds. By the
time I investigated, I was already booted into regular CachyOS 7.4.0-6. Both
TI amps and the Realtek codec had drivers attached. `/proc/asound/pcm` gave me
a much more useful map than the desktop's generic device names:

| Device on `amdsoundwire` | Connection |
| --- | --- |
| 0 | Headphones |
| 1 | Headset microphone |
| 2 | Internal speakers |
| 4 | Internal digital microphone |

The first surprise was that my default microphone was a virtual echo
canceller listening to **device 1**. I didn't have a headset plugged in.
`pw-link -l` showed the connection; the sound settings panel didn't.

The second was that the missing HiFi profile wasn't evidence of a missing
kernel driver. WirePlumber logged `Failed to get the verb HiFi`. My old
configuration expected amp switches that weren't in the actual control list.
My user configuration also forced Pro Audio. And the stock ALSA UCM data I
had installed (1.2.16.1) didn't ship a `tas2783.conf` to fall back to.

## Two lines instead of a fork

ALSA's Use Case Manager tells the desktop which hardware endpoints correspond
to speakers, headphones and microphones. I wanted to keep the distribution's
headset and microphone logic. The model-specific wrapper is just:

```text
<sof-soundwire/sof-soundwire.conf>
If.codec_default.Append.Define.-SpeakerCodecFile "px13-hn7306ea"
```

That second line changes the speaker file the stock profile includes.
[The speaker definition](ucm/Speaker.conf) selects playback device 2 and
checks whether each of the four speaker switches exists before using it.
It leaves volume to software rather than guessing at amplifier settings.

With that routing in place and the forced profile set aside, HiFi returned.
I could hear two short tones at 45% software volume. Both amps woke up.
I didn't need to boot the custom kernel. I wouldn't copy my volume setting
blindly: start low and raise it gradually.

## The microphone

My five-second voice test looked loud on a meter. But after the initial
transient, neither channel crossed zero. Their averages were about −27%
and −36% of full scale. That's a large DC offset, not a measurement of
how loud my voice was.

A useful experiment was to play a 912 Hz tone and measure just that frequency
before, during and after playback. Both channels responded. The microphone
was hearing the room. Turning up its gain would also amplify the offset.

I added an [80 Hz high-pass filter](examples/60-px13-mic.conf) in PipeWire.
The important detail was `node.linger = true`. Without it, WirePlumber
removed the filter when it started before the physical mic appeared.
`node.dont-fallback = true` keeps it from silently choosing the headset.

In the repeat test the largest absolute channel average in the measured
quarter-second windows after startup was below 0.05% of full scale. The tone
still came through, and the voice test worked. That's a workaround for the
signal I measured; I haven't isolated the cause of the offset.

If you have the same symptom, first check `pactl list short sources`.
Replace the example's `target.object` with **your** physical HiFi mic name;
the PCI address can differ. Place the reviewed file in
`~/.config/pipewire/pipewire.conf.d/`, log out and back in, then choose
**PX13 Internal Microphone**. To undo it, move the file out of that directory,
log back in and choose the original mic. Skip the filter if your mic is fine.

## The two settings I didn't want to ship as defaults

My local package also carried a Realtek RT721 rule and an AMDGPU option.
I checked the running system, not just the files. The codec's `power/control`
read `on`, and the graphics driver's `dcdebugmask` read `16`, the decimal
form of `0x10`. The first prevents runtime suspension of the matching codec.
The second disables panel self refresh.

It's tempting to leave everything in place once you have sound. But I hadn't
compared headset behavior after idle with and without that rule. Nor had I
proved why the screen sometimes didn't wake, or measured battery life.
Calling those settings “power optimizations” would be backwards: they turn
off power-saving features. I kept [both examples](MIGRATION.md) available
so someone with a working display doesn't have to change it to fix audio.

## When to retire the workaround

[ALSA now has a TAS2783 speaker profile upstream](https://git.alsa-project.org/?p=alsa-ucm-conf.git;a=blob;f=ucm2/sof-soundwire/tas2783.conf;hb=HEAD).
Check what your distribution actually ships. If its stock profile works,
let it own the routing. A model override can hide improvements just as
easily as it can fill a gap.

My successful tests were on one EA laptop, with a separate RT721 power rule
and display setting still present. The public package leaves both opt-in. I haven't
verified the EAC variant, headset switching, or reliability after sleep.
Those are separate tests, just as hearing a tone is different from reading
`RUNNING`.
