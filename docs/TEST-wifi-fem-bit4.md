# Test: is chipcontrol bit 4 enough for 5 GHz after sleep?

Instructions for Claude Code, run on the MacBookPro13,2 from a checkout of the
`wifi-fem-bit4` branch ([PR #22](https://github.com/GregGagnon/MBP-2016/pull/22)).

## The question

A sleep on battery cuts power to the BCM43602 Wi-Fi chip. 5 GHz networks still show up
afterwards, but every join fails until a reboot. The `wifi-fem` on `main` fixes this by
restoring every register bit the sleep changes: 6 of 6 battery sleeps returned to 5 GHz,
against 0 of 11 without it.

This branch restores only bit 4 of `chipcontrol`, as Linux commit
[`dab5da625c6c`](https://git.kernel.org/torvalds/c/dab5da625c6c) does. That commit was
not tested on a 13,2. Find out whether bit 4 alone is enough here.

## Rules

- Change nothing in the script during the test. If it fails, record that and stop.
- The user does every sleep, wake, charger change and reboot. Ask for one at a time and
  say how long to wait.
- Sleep by closing the lid or with `systemctl suspend`. Do not use `rtcwake -m mem`: it
  bypasses systemd, so `wifi-fem` would not run.
- Do not run `wifi-fem`, reload `brcmfmac` or rebind the chip by hand between cycles.
  That would spoil the result.
- Log every cycle in `~/wifi-5ghz/NOTES.md` as it finishes. Sleep can drop the session's
  connection, so read that file first when resuming.
- Ask before committing, pushing, merging or posting to the pull request.

## Set up

Start from a fresh boot, because a reboot is what restores the full register state.

```bash
git branch --show-current        # wifi-fem-bit4
cat /sys/class/dmi/id/product_name; uname -r
lspci -nnv -d 14e4:43ba | head -3   # note the subsystem ID, expected 106b:0157
cat /sys/power/mem_sleep         # expected [deep]
sudo rpm-ostree usroverlay
sudo install -m 755 files/system-mbp-2016/usr/libexec/wifi-fem /usr/libexec/wifi-fem
cmp files/system-mbp-2016/usr/libexec/wifi-fem /usr/libexec/wifi-fem && echo installed
```

The overlay lasts until the next reboot. **After any reboot, repeat the last three
commands** or the old script will be the one under test.

Stop and tell the user if:

- the model is not `MacBookPro13,2`
- deep sleep is not selected
- the kernel already contains commit `dab5da625c6c` (mainline after 7.4, or a stable
  release that lists it), since the driver would then set bit 4 itself

Connect to the 5 GHz network and confirm it before the first sleep:

```bash
IF=$(ls "/sys/bus/pci/devices/$(lspci -D -d 14e4:43ba | cut -d' ' -f1)/net")
iw dev "$IF" link | grep -E 'SSID|freq|signal'     # freq above 5000 is 5 GHz
```

## Each cycle

1. Record the time and the power source: `date; cat /sys/class/power_supply/A*/online`
   (1 is AC, 0 is battery).
2. The user sleeps the laptop for the time given below, then wakes it.
3. Wait 60 seconds, then run:

   ```bash
   journalctl -b -t wifi-fem -n 3 -o short-iso
   iw dev "$IF" link | grep -E 'SSID|freq|signal'
   ```

4. If it is on 2.4 GHz, try 5 GHz before calling it a failure. Roaming is off, so the
   laptop stays on whichever band it joined first:

   ```bash
   nmcli -f BSSID,SSID,FREQ,SIGNAL device wifi list --rescan yes
   nmcli connection up "<connection name>" ap <BSSID of the 5 GHz network>
   ```

5. On a failed join, save the evidence:

   ```bash
   journalctl -b --since "-5 min" | grep -iE 'brcmfmac|wifi-fem|ASSOC-REJECT|PM: suspend'
   ```

A cycle passes if 5 GHz connects, by itself or in step 4. Note which.

**A battery cycle only counts if the chip lost power**, which the log shows:

| Log | Meaning |
| --- | --- |
| `before: chipcontrol=01000000`, `after : chipcontrol=01000010` | The chip lost power and bit 4 was restored. The cycle counts. |
| `bit 4 already set` | The chip kept power. Expected on AC. On battery, repeat the cycle with a longer sleep. |
| `ERROR ...` or no new line | The script did not do its job. Not a result about bit 4: find out why first. |

On counted cycles, check that `after` also shows `gpioout=00000006` and
`gpioouten=00000007`. That proves the GPIO pins were left wiped.

## Cycles to run

- [ ] 6 on battery, 2 minutes or more each
- [ ] 1 on battery, 30 minutes or more
- [ ] 2 on AC, 2 minutes or more each
- [ ] After the last battery cycle, 30 minutes of normal use on 5 GHz with no drops

Then check for firmware trouble. This should print nothing:

```bash
journalctl -b -k | grep -E 'brcmf.*(Timeout|failed)'
```

If it prints something, check whether the same lines appear in earlier boots that used
the old script before blaming this change.

This branch also leaves the chip's slow sleep clock setting unrestored. Ask the user to
watch for faster battery drain or dropped connections over the next few days. That is a
separate question and does not decide this test.

## Report

Give the user a table with one row per cycle (time, power, sleep length, log line, band,
joined by itself or by hand), plus the kernel version and subsystem ID.

- **Every counted cycle passes:** bit 4 is enough on this 13,2. The pull request can be
  merged, and the numbers support asking for a stable backport of `dab5da625c6c`.
- **5 GHz fails after a cycle where bit 4 was restored:** repeat it once. If it fails
  again, bit 4 is not enough. Do not merge; keep the version on `main`, and report the
  result to the author of the kernel commit.
- **Mixed results:** say so, and run more battery cycles before concluding anything.

Reboot to return to the installed script. Delete this file before merging, or once the
result is recorded in the pull request.
