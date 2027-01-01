# Fix 5 GHz Wi-Fi after sleep on MacBookPro13,2

Dec 31, 2026 · @Gregory Gagnon

## Goal and known facts

Make this MacBook Pro rejoin 5 GHz Wi-Fi after every wake, on battery and on AC, then build the fix into the BlueBuild (Fedora Atomic) image.

**Symptom.** After waking on battery, 5 GHz networks still appear in scans but every join fails, and the machine falls back to 2.4 GHz.

**Likely cause.** Deep (S3) sleep cuts power to the BCM43602 Wi-Fi chip. That wipes 5 GHz front-end settings that Apple’s firmware makes at cold boot and the stock Linux firmware never restores.

| Evidence | Machine | Finding |
| --- | --- | --- |
| [macbookpro13-3-linux](https://github.com/noahprundeanu/macbookpro13-3-linux) | 13,3 | `chipcontrol` is `01400090` after a cold boot and `01000000` after suspend; GPIO 12–14 and one PMU register also change |
| [Kernel patch proposal](https://github.com/omacom/omarchy-pkgs/pull/5619) (summary only read) | 14,2, board 106b:0157 | A chip reset clears `chipcontrol` bit 4 and the firmware does not set it again |
| [mbp143-wifi](https://github.com/dnlbtz/mbp143-wifi) | 14,3, 13,3 and 13,2 | Patched firmware sets `chipcontrol` to `01400010` under mask `01400090`, as macOS does |

**Not yet proven on a 13,2:**

- That these registers change in the same way here
- That the patched firmware keeps 5 GHz after sleep; its 13,2 test, on Fedora 43, covered 2.4 GHz signal only
- Why the fault appears on battery and not on AC

## Rules for Claude Code

- Work through the phases in order. Stop at the first fix that passes the test in Phase 2.
- Keep a log at `~/wifi-5ghz/NOTES.md`: each command, its result, and the next step. Sleep and reboots will interrupt the session, so read this file first when resuming.
- Ask before every sleep, reboot, kernel argument change, commit or push. The user closes the lid, unplugs the charger and reboots.
- Warn the user before any step that drops Wi-Fi. Clone repositories and download everything first.
- Read each third-party script before running it with `sudo`. Stop if it differs from what this document describes.
- Write to chip registers only in Phase 3, and only with values measured on this machine.
- Never set `FORCE=1` on the macbookpro13-3-linux installer. Its values and PCI address are for the 13,3.
- Never commit the generated board file (`.txt`) to a public repository. It holds this card’s calibration and a MAC address.
- Do not spend time on driver reloads, PCI rescans, regulatory domain changes or `feature_disable` flags as the fix. [A 13,2 owner](https://gist.github.com/bgausden/c7f8a3737c1e52a260dfcdb1fb2e90b2) tried them all without success.
- Report what was measured. If a result is ambiguous, repeat the test before drawing a conclusion.

## Phase 1: Measure the fault

Confirm the machine and record its starting state. Stop if the model is not `MacBookPro13,2` or no `14e4:43ba` device is listed.

```bash
mkdir -p ~/wifi-5ghz && cd ~/wifi-5ghz
cat /sys/class/dmi/id/product_name
lspci -Dnnk -d 14e4:43ba
uname -r; rpm-ostree status; cat /proc/cmdline
cat /sys/power/mem_sleep
iw reg get; iw dev
ls -l /usr/lib/firmware/brcm/ | grep 43602
ls -lR /usr/lib/firmware/updates 2>/dev/null
```

Fetch both projects and point the measuring script at this machine’s PCI address, which is probably `0000:02:00.0`:

```bash
git clone https://github.com/noahprundeanu/macbookpro13-3-linux
git clone https://github.com/dnlbtz/mbp143-wifi
BDF=$(lspci -D -d 14e4:43ba | cut -d' ' -f1); echo "$BDF"
sed -i "s/0000:03:00.0/$BDF/" macbookpro13-3-linux/wifi-5ghz-resume/tools/wifi-regs.py
```

The script detaches the Wi-Fi driver, reads the registers, and reattaches it. Wi-Fi drops briefly.

1. Ask the user to shut down fully and power on. A warm restart from macOS can leave the chip in a different state.
2. Confirm a 5 GHz connection with `iw dev`, then run `sudo python3 wifi-regs.py good` from the `tools` folder.
3. Reboot, because detaching the driver may itself disturb 5 GHz. Confirm 5 GHz again.
4. Have the user sleep the machine on battery for two minutes, then wake it. Confirm that 5 GHz joins fail.
5. Save the evidence with `journalctl -b -k | grep -iE 'brcmfmac|PM: suspend'`, then run `sudo python3 wifi-regs.py bad`.
6. Reboot and repeat the sleep on AC. Record whether 5 GHz survives.

Copy the printed `good -> bad` differences into the notes. These four matter most:

| Register | Name in the output | 13,3 good | 13,3 bad |
| --- | --- | --- | --- |
| chipcontrol | `cc+028` | `01400090` | `01000000` |
| gpioout | `cc+064` | `00006006` | `00000006` |
| gpioouten | `cc+068` | `00007007` | `00000007` |
| PMU chipcontrol 2 | `pmu_chipctl[ 2]` | `903aaa2a` | `d032aa2a` |

If none of them differ, the cause is something else. Skip the wake hook in Phase 3 and tell the user.

## Phase 2: Test the patched firmware

Try mbp143-wifi first, because it makes the firmware set the front end itself. The temporary overlay makes `/usr` writable until the next reboot, so a reboot undoes the firmware change.

Start from a fresh boot on 5 GHz:

```bash
sudo rpm-ostree usroverlay
cd ~/wifi-5ghz/mbp143-wifi
mkdir -p share && cp firmware/* board/* share/
grep -q '^country=' conf/setup.conf || echo 'country=US' >> conf/setup.conf
sudo MBP143_WIFI_SHARE="$PWD/share" MBP143_WIFI_CONF="$PWD/conf/setup.conf" \
  python3 setup/mbp143-wifi-setup install
```

Set the country explicitly, since the setup can otherwise default to Germany. Change `US` if the machine is used elsewhere.

Expect two new files in `/usr/lib/firmware/updates/brcm/`: `brcmfmac43602-pcie.bin` and `brcmfmac43602-pcie.Apple Inc.-MacBookPro13,2.txt`. If the setup reports an error, save its output and reboot.

Copy both files to `~/wifi-5ghz/generated/` before any reboot, because the overlay is discarded.

### Pass test

Use this test for every fix in this document. A fix passes only if every cycle succeeds:

- [ ] 5 GHz connects before the first sleep
- [ ] Five sleeps on battery, at least two minutes each, all return to 5 GHz
- [ ] One sleep on battery of 30 minutes or more returns to 5 GHz
- [ ] Two sleeps on AC return to 5 GHz
- [ ] 2.4 GHz still connects
- [ ] No repeated `brcmf_msgbuf_query_dcmd: Timeout` lines in `journalctl -b -k`

Allow 60 seconds after each wake, then check:

```bash
IF=$(ls "/sys/bus/pci/devices/$(lspci -D -d 14e4:43ba | cut -d' ' -f1)/net")
iw dev "$IF" link | grep -E 'SSID|freq|signal'
```

A frequency above 5000 is 5 GHz. If it shows 2.4 GHz, force a 5 GHz join before recording a failure, since the network manager may simply have chosen the other band.

## Phase 3: Fallbacks

Use these only if the patched firmware fails the pass test. Reboot first to clear the overlay.

### Option A: Restore the registers on wake

Adapt `wifi-fem` and `wifi-fem.sleep` from `macbookpro13-3-linux/wifi-5ghz-resume/`:

1. Change `BDF` to this machine’s PCI address.
2. Replace the 13,3 values with the differences measured in Phase 1. Change only bits that differ between `good` and `bad`, and leave all others as read.
3. Keep the script’s existing checks: the chip ID test, the window test, and the cleanup that reattaches the driver.
4. Show the user the finished script and the measured values. Get approval before the first register write.
5. Run it once by hand after a bad wake. If 5 GHz returns, the cause is confirmed.
6. Run `sudo rpm-ostree usroverlay`, then install the script as `/usr/local/sbin/wifi-fem` and the hook as `/usr/lib/systemd/system-sleep/wifi-fem`, both executable.
7. Run the pass test. Check `journalctl -b -t wifi-fem`, and look for SELinux denials if the hook does not run.

`/usr/local` is persistent on Fedora Atomic, so delete `/usr/local/sbin/wifi-fem` if this option is abandoned.

### Option B: Use s2idle instead of deep sleep

This avoids the power loss but costs battery. The 13,2 owner who uses it measured about 10.8% drain per hour overnight.

Test it until the next reboot:

```bash
echo s2idle | sudo tee /sys/power/mem_sleep
```

That owner also boots with `pcie_port_pm=off`. If s2idle alone fails, ask the user before testing both arguments:

```bash
sudo rpm-ostree kargs --append-if-missing=mem_sleep_default=s2idle \
  --append-if-missing=pcie_port_pm=off
```

Undo with `sudo rpm-ostree kargs --delete-if-present=mem_sleep_default=s2idle --delete-if-present=pcie_port_pm=off`.

Run the pass test, then measure battery drain over at least two hours asleep. Let the user decide whether that drain is acceptable.

## Phase 4: Make it permanent

Add only the fix that passed to the BlueBuild image repository. Read the recipe and follow its existing layout.

| Fix that passed | What to add |
| --- | --- |
| Patched firmware | The two generated files, at `/usr/lib/firmware/updates/brcm/` |
| Wake hook | The script at `/usr/libexec/wifi-fem` and the hook at `/usr/lib/systemd/system-sleep/wifi-fem`, with the hook’s path updated |
| s2idle | The kernel arguments, through the recipe’s kernel argument module |

**If the image repository is public,** do not add the generated board file to it. Ask the user to choose:

- Make the repository and the published image private.
- Keep both firmware files on the machine, in `/etc/firmware/brcm/`, and add the kernel argument `firmware_class.path=/etc/firmware`. Test this on a fresh boot, because SELinux may block the read.

The firmware binary is Broadcom’s, so include its licence file wherever the firmware is distributed.

Work on a branch and show the user the diff before committing. After the image builds, have the user rebase or update and reboot, then run the pass test again without any overlay. `rpm-ostree rollback` returns to the previous image.

## Done when

- [ ] The pass test succeeds on the built image
- [ ] `NOTES.md` records the register differences, the fix chosen and why
- [ ] No leftover test files remain in `/usr/local/sbin`, and no unused kernel arguments remain
- [ ] The user has a short summary: cause, fix, how to undo it, and anything still unexplained, including the battery and AC difference
