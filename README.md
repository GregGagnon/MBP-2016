# MBP-2016 &nbsp; [![bluebuild build badge](https://github.com/greggagnon/mbp-2016/actions/workflows/build.yml/badge.svg)](https://github.com/greggagnon/mbp-2016/actions/workflows/build.yml)

A Fedora Silverblue 45 image (GNOME) for the **2016 13-inch MacBook Pro with Touch Bar,
MacBookPro13,2** (Intel, Apple **T1**, not T2). It bakes in the out-of-tree drivers and
fixes this machine needs, so updates are just `bootc upgrade` with no DKMS, akmods or layering.

| Area | How |
|---|---|
| Touch Bar (keys, Fn layer, idle blanking, after sleep) | T1 `apple-ibridge` / `apple-touchbar` kmods, loaded from the initramfs |
| Speakers / microphone (CS8409) | Patched `snd-hda-codec-cs8409` kmod (Apple amp init, resume reinit) |
| Wi-Fi 2.4 + 5 GHz (BCM43602) | Board NVRAM, `brcmfmac-wcc` in initramfs, roaming off, Bluetooth coexistence |
| Deep sleep (S3) | Sleep hook for NVMe, Thunderbolt, Wi-Fi and T1; NVMe D3cold guard |
| USB-C / Thunderbolt | Hotplug runtime fix, DisplayPort re-init after resume |
| Power | Mac-specific TuneD Power Saver profile, SMC fan floor, lid-on-AC locks instead of suspending |
| Keyboard / trackpad | In-kernel `applespi`, included in the initramfs so it works at a LUKS prompt |

> [!WARNING]
> Experimental hardware enablement for one model. Read upstream's
> [known issues and safety rules](https://github.com/rcarmo/fedora-silverblue-macbook/blob/main/docs/KNOWN-ISSUES.md)
> before installing. Never play audio straight to `hw:0,0`; use PipeWire at low volume.

## Software

| App | Source |
|---|---|
| Claude Code CLI (`claude`) | Anthropic's dnf repo (`files/dnf/claude-code.repo`) |
| Claude Desktop | Anthropic's official Linux beta `.deb`, verified and unpacked by `install-claude-desktop.sh` (Fedora isn't officially supported yet) |
| ChatGPT desktop | OpenAI's dnf repo (`files/dnf/chatgpt.repo`; key vendored in `files/system/etc/pki/rpm-gpg/`) |
| Codex CLI (`codex`) | Latest GitHub release, `install-release-tools.sh` |
| Ghostty | COPR `scottames/ghostty` |
| Rex | Superlogical's dnf repo (`files/dnf/rex.repo`) |
| Google Chrome + **Apple Music** app | Google's dnf repo; `Apple Music` launcher opens music.apple.com in Chrome app mode |
| Quarto | Latest GitHub release into `/usr/lib/quarto`, `install-release-tools.sh` |
| R, Neovim, Emacs, btop | Fedora |
| GitHub CLI (`gh`) | GitHub's dnf repo |
| LibreOffice | Flathub (installed on first boot) |

Apps from repos and releases update with each image build, not in-app; run `sudo bootc upgrade`.

Per-user steps after installing:
- **Rex:** run `rex server install` once to start your server at boot (it enables the user
  socket and lingering).
- **Apple Music:** sign in once in the app window. If playback stops at 30-second
  previews, check `chrome://components` → Widevine.
- **R packages** install into your home library (`~/R`); compilers are in the image.
- **Claude Desktop Cowork** (the VM-based mode) needs QEMU, which isn't in the image.

## Where the hardware support comes from

The drivers and configuration are vendored from
**[rcarmo/fedora-silverblue-macbook](https://github.com/rcarmo/fedora-silverblue-macbook)**
(hardware-validated on Fedora Silverblue 45, kernel 7.3), which builds on
[AJ-dev-i60/t1-touchbar](https://github.com/AJ-dev-i60/t1-touchbar),
[davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) and
[kernel bug 193121](https://bugzilla.kernel.org/show_bug.cgi?id=193121) (Wi-Fi NVRAM).
Driver sources are GPL-2.0; upstream's scripts are MIT (see `files/upstream/rcarmo/LICENSE`).

```
files/upstream/rcarmo/        pristine copy, pinned in UPSTREAM (never edited by hand)
  packaging/*.spec, tarballs/ kmod specs + exact Source0 tarballs
  rebuild-kit/files/          config, NVRAM, helper scripts
files/scripts/
  install-macbook-config.sh   installs the kit; /usr/local -> /usr; fixed Wi-Fi MAC
  build-macbook-kmods.sh      rpmbuilds the specs for the image kernel, installs, verifies
  lib/supported-kernels.sh    reads the kernel series the audio spec accepts
files/local/wifi-macaddr      this image's locally administered Wi-Fi MAC
files/system/                 local additions (applespi in the initramfs)
scripts/sync-upstream.sh      re-vendor upstream (used by CI, or by hand)
scripts/base-image-kernel.sh  kernel version of the base image, from the registry
```

Differences from upstream's manual install: helpers live in `/usr/sbin` (on Atomic,
`/usr/local` is in `/var` and image updates never reach it); the drivers are built as
kernel-specific kmods at image build time instead of akmods on the laptop; kernel
arguments come from `bootc` kargs.d; the Wi-Fi NVRAM uses one fixed MAC instead of a
random one per install.

## Staying up to date

Two automated checks run daily (`.github/workflows/upstream-watch.yml`), before the 06:00 UTC build:

- **Upstream sync.** Re-vendors upstream. When anything the image uses changes, it
  opens (or updates) a pull request from the `upstream-sync` branch with the upstream
  commit list, package version changes and supported kernel series, and starts a test
  build. That build is published as `:br-upstream-sync-45`, so you can try it on the
  laptop before merging. Documentation-only upstream commits are ignored.
- **Kernel watch.** Compares the base image's kernel with the series the audio driver
  accepts (today 7.2 and 7.3). The driver refuses unreviewed kernels, so when Fedora
  45 moves to 7.4 the image build **fails on purpose** and `:latest` stays on the last
  good image instead of shipping without sound. The watch opens an issue explaining
  this and closes it once a supported kernel is back. When upstream adds 7.4 support,
  the sync PR arrives and the series shown in the PR changes.

To sync by hand: `scripts/sync-upstream.sh [ref]`, then review `git diff`.

**One-time repo setting:** the sync job needs permission to open pull requests:
Settings → Actions → General → Workflow permissions → tick *Allow GitHub Actions to
create and approve pull requests*.

## Installation

### What "switching" means

Fedora Silverblue is image-based. The whole operating system (`/usr`, the kernel,
drivers) comes from one container image in a registry, and `bootc` manages which image
the system follows. A fresh install follows Fedora's stock image. Switching points it at
this one instead: stock Silverblue 45 plus the MacBook drivers and fixes.

- `bootc switch` downloads the image and adds it as a new boot entry next to the current
  system. Nothing changes until you reboot.
- Your home folder, user account, Flatpak apps and settings in `/etc` carry over; only
  the OS underneath is replaced.
- The previous system stays available: pick it from the boot menu, or run
  `sudo bootc rollback`.
- You switch twice because a fresh install doesn't yet trust this image's signing key.
  The first switch installs the image (and that key) unchecked; the second
  (`--enforce-container-sigpolicy`) makes every later update verify the signature.
- After that, `sudo bootc upgrade` (or automatic updates) pulls the newest build: the
  daily rebuilds and any merged upstream-sync PRs.

### Steps

1. Install **Fedora Silverblue 45** normally. Keep Apple's partitions (EFI p1, macOS/T1
   recovery p2) untouched. Stock Wi-Fi may only work on 2.4 GHz or not at all before the
   image is applied, so have a USB Ethernet adapter or phone tethering ready.
2. Switch to this image (see above), first unsigned (to get the signing policy), then signed. Use
   `bootc`, not `rpm-ostree rebase`: only `bootc` applies the image's kernel arguments.
   ```
   sudo bootc switch ghcr.io/greggagnon/mbp-2016:latest
   systemctl reboot
   sudo bootc switch --enforce-container-sigpolicy ghcr.io/greggagnon/mbp-2016:latest
   systemctl reboot
   ```
3. Updates: `sudo bootc upgrade` (or GNOME Software / automatic updates).

The image always uses the Fedora version in `recipes/recipe.yml` (pinned to 45).

## After the first boot

```bash
cat /proc/cmdline | tr ' ' '\n' | grep -E 'firmware_class|roamoff'   # both present
modinfo -n snd_hda_codec_cs8409     # .../extra/macbook-cs8409/...
lsmod | grep -E 'apple_(ibridge|touchbar)'
iw phy | grep -E 'Band [12]'        # both bands
for d in /sys/bus/hid/devices/0003:*; do echo "$(basename $d) -> $(readlink $d/driver | xargs -r basename)"; done
```

Then check the Touch Bar (keys, Fn, blanks after 5 minutes idle), speakers at low
PipeWire volume, the microphone and Wi-Fi. Test suspend attended, on battery, with
USB-C data devices unplugged, and look for `PM: suspend entry (deep)` in `journalctl -k`.

## Troubleshooting

- **Touch Bar boot hang:** at the bootloader, add both
  `rd.driver.blacklist=apple_ibridge,apple_touchbar` and
  `modprobe.blacklist=apple_ibridge,apple_touchbar` for that boot. Or pick the
  previous deployment in the boot menu.
- **Touch Bar dark, modules loaded:** run the HID binding loop above. If
  `0003:05AC:8600.0002` is bound to `hid-sensor-hub`, the sensor driver has taken the
  Touch Bar interface (this happened on the old Arch setup). The fix there was a
  modprobe.d file blocking `hid_sensor_hub` and `hid_sensor_als`; add it under
  `files/system/usr/lib/modprobe.d/` if it shows up here.
- **Don't** live-unbind the iBridge, reload `snd_hda_codec_cs8409`, or rebind the HDA
  controller after sleep: see upstream's safety rules.
- **No sound after an update:** check `modinfo -n snd_hda_codec_cs8409` points into `extra/`.

## Verification

These images are signed with [Sigstore](https://www.sigstore.dev/)'s [cosign](https://github.com/sigstore/cosign). You can verify the signature by downloading the `cosign.pub` file from this repo and running the following command:

```bash
cosign verify --key cosign.pub ghcr.io/greggagnon/mbp-2016
```
