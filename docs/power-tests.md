# PX13 resume and battery test protocol

These are **manual experiments**, not CI tasks. Save work, keep the laptop
on a hard surface with the charger nearby and have a known-good boot option.
Don't leave a machine with unreliable sleep in a bag. Stop on abnormal heat,
unexpected shutdown, a black screen or low battery. Don't disable thermal
protection or change firmware, drivers and power settings together.

## Baseline

Use the same BIOS, kernel, audio stack, ambient conditions, power profile,
brightness, refresh rate, radios, peripherals and applications for A and B.
Record the [matrix fields](compatibility.md), whether a dock is attached and
the one setting under test. Start with your working baseline (A). If comparing
an optional setting (B), follow [migration and rollback](../MIGRATION.md).
Repeat A after B to check whether the failure follows the change.

Take a snapshot before and after every trial. These reads do not initiate sleep:

```sh
date +%s
head /sys/power/mem_sleep /sys/power/suspend_stats/{success,fail,last_failed_step}
head /sys/module/amdgpu/parameters/dcdebugmask
head /sys/bus/soundwire/devices/*025d:0721*/power/control
head /sys/class/power_supply/BAT0/{status,energy_now,energy_full,capacity}
```

Use Bash. Replace `BAT0` if necessary. Note missing counters rather than
substituting zeros. The bracketed sleep mode is active (`[s2idle]` on the
test EA). `power/control=on` and a mask of `16` describe policy, not success.

## Resume: test the panel separately from the OS

1. Verify panel brightness, keyboard, Wi-Fi, a quiet left/right sample and a
   short spoken mic test while awake. Disconnect external displays for the
   initial run. Check `mise run doctor:suspend` for the three logind policies.
   A desktop may take over lid handling. Verify actual entries in the journal.
2. For comparable AC and battery tests use the desktop's **Suspend** command
   with the lid open. Wait 60 seconds and wake with the same supported input.
   Separately test closing and reopening the lid where lid suspend is enabled.
   If external power or dock policy is `ignore`, a blank screen on closure may
   be display-only. Do not count that as sleep. Time the first visible image
   and responsive unlock screen with a separate clock.
3. Take the second snapshot. Require exactly one additional successful
   suspend, no added failures, a usable internal display within 15 seconds
   of the wake request, and the same working devices as before. This is a project
   test threshold, not a firmware specification. Mark missing evidence or
   no suspend entry as inconclusive. Record a display failure even if the
   OS resumed. If already available, an external display or existing remote
   session can help distinguish a black panel from a system hang.
4. Run five trials on AC and five on battery per configuration. Report
   passes/attempts, incomplete trials and worst observed wake time separately.
   Test a dock or a longer interval as a separate series, not a replacement.
5. On failure, note the time and LED/panel state, stop the series and recover
   using your normal safe procedure. Inspect `journalctl -k -b` (or `-b -1`
   after reboot if retained) for suspend entry/exit, AMDGPU and SoundWire
   errors. Redact identifiers before sharing. Revert only the last change.

For a battery-only black screen, compare the lid-open Suspend control and
lid-close test **on battery**, undocked. Note when you open the lid and
when you try a second wake input. If the machine is already reachable while
black, check `mise run doctor:suspend` and `mise run doctor:display` before
changing anything. Did the lid read open? Did resume occur before or only
after that second input? A responsive OS with a dark panel points to a
different investigation than a missing lid wake. `logind` counts are bounded
to the last 100 matching messages per boot, not paired events. A UPower
request alone doesn't explain why the machine slept. An abrupt end to a
journal is inconclusive; never infer a specific driver fault from it.

## Battery: distinguish awake idle from suspend drain

Run `mise run doctor:battery` on AC, after unplugging, and after reconnecting.
Check the power source, active profile, platform and CPU0 EPP separately.
[BatteryAware](https://upower.pages.freedesktop.org/power-profiles-daemon/gdbus-org.freedesktop.UPower.PowerProfiles.html)
means the daemon tracks power-source changes, not that it must leave performance
mode. Check `powerprofilesctl list-holds` before attributing a choice to an app.
Treat a zero kernel cycle counter and UPower `N/A` as unknown. Full/design
is a reported estimate, not an independent capacity measurement.

Only proceed to longer sleep after short resumes work. Use the same starting
charge range (for example 70–80%), unplug AC and USB power, confirm
`Discharging` and allow ten minutes to settle. Stop before 25%. Use the
same battery and measurement units throughout.

- **Awake idle:** keep the screen on at fixed brightness with no playback,
  downloads or foreground work for 30 minutes. Verify the suspend counters
  did not change. Record any automatic dimming or workload as a confounder.
- **Suspended:** record a snapshot immediately before the verified sleep trigger. Wait
  two hours, wake once and record the next snapshot promptly. Check for one
  successful suspend and no intervening wakes in the journal. This measures
  the whole interval including transition overhead, not pure sleep power.

Discard comparisons involving charging, clock changes, unexpected wakes or
negative energy loss. Keep failed wake attempts in the reliability results.
Repeat each condition three times; report median and range, not the best run.

`energy_now` is in µWh. Divide the start minus end reading by 1,000,000 for
Wh lost. Divide Wh by elapsed hours for average W. For example, **illustrative
only**, 48,000,000 → 47,200,000 over 7,200 seconds means 0.8 Wh or 0.4 W.
For percentage points per hour, divide the difference in `capacity` by hours.
If only `charge_now` (µAh) exists, do not treat it as energy. Report mAh/h
or percentage points/h separately. See the [kernel unit definitions](https://docs.kernel.org/power/supply-class.html).

| Config / trial | AC or battery | Mode | Start/end epoch | Start/end µWh | Δ success/fail | Panel seconds | Audio/mic | W | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A / 1 | | | | | | | | | |
