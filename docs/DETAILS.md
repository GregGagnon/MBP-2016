# MBP-2016 in detail

The [README](../README.md) covers what the image is and how to install it. This file has
the rest: what is in the image and where it comes from, how the repository keeps itself
current, and what to do when something fails.

- [Software](#software)
- [Per-user setup](#per-user-setup)
- [Where the hardware support comes from](#where-the-hardware-support-comes-from)
- [Staying up to date](#staying-up-to-date)
- [What "switching" means](#what-switching-means)
- [After the first boot](#after-the-first-boot)
- [Test results](#test-results)
- [Troubleshooting](#troubleshooting)
- [Verification](#verification)

## Software

| App | Source |
|---|---|
| Claude Code CLI (`claude`) | Anthropic's dnf repo (`files/dnf/claude-code.repo`); its own update check is turned off in `/etc/claude-code/managed-settings.d/10-image-updates.json` |
| Claude Desktop | Anthropic's official Linux beta `.deb`, verified and unpacked by `install-claude-desktop.sh` (Fedora isn't officially supported yet) |
| ChatGPT desktop | OpenAI's dnf repo (`files/dnf/chatgpt.repo`; key vendored in `files/system/etc/pki/rpm-gpg/`) |
| Codex CLI (`codex`) | GitHub release pinned in `files/local/release-tools.lock`, `install-release-tools.sh` |
| Ghostty | COPR `scottames/ghostty` |
| Rex | Superlogical's dnf repo (`files/dnf/rex.repo`) |
| Google Chrome + **Apple Music** app | Google's dnf repo; `Apple Music` launcher opens music.apple.com in Chrome app mode |
| Quarto | GitHub release pinned in `files/local/release-tools.lock`, into `/usr/lib/quarto` |
| R, Neovim, Emacs, btop | Fedora |
| Doom Emacs support: cmake, libtool, libvterm-devel (vterm), enchant2-devel (jinx), mu + mu4e (`maildir-utils`), mbsync (`isync`), msmtp, pandoc, ShellCheck | Fedora; Doom itself and its config live in `$HOME` (see [Per-user setup](#per-user-setup)) |
| Shell tools: zsh (+ autosuggestions, syntax highlighting), tmux, fzf, ripgrep, fd, bat, eza, zoxide, thefuck (+ python3-setuptools), lazygit, uv, git-lfs | Fedora |
| yazi, topgrade | COPRs `lihaohong/yazi`, `lilay/topgrade` |
| atuin, sesh, tealdeer (`tldr`) | GitHub releases pinned in `files/local/release-tools.lock` |
| GitHub CLI (`gh`) | GitHub's dnf repo |
| 1Password + `op` CLI | 1Password's RPM repo, through BlueBuild's `bling` module (fixed `onepassword` groups; `op-ssh-sign` signs git commits) |
| chezmoi | Fedora; applies your dotfiles (see [Per-user setup](#per-user-setup)) |
| Tailscale, Syncthing | Fedora; `tailscaled` runs at boot, Syncthing in each user's session (see [Per-user setup](#per-user-setup)) |
| restic, direnv, duf, ncdu, hyperfine, fastfetch, strace, lm_sensors, nmap, iperf3, GNOME Tweaks, JetBrains Mono | Fedora |
| git-delta (`delta`), yq, pdfgrep, ocrmypdf, mpv, yt-dlp | Fedora |
| LibreOffice, Papers (PDF viewer), Showtime and Celluloid (video), Decibels (audio), Calculator, Text Editor, Extension Manager, Flatseal | Flathub (installed on first boot) |

Apps update with the image, not in-app; run `sudo bootc upgrade`. Packages from dnf
repositories (and Claude Desktop, from Anthropic's signed apt repository) are taken at
their newest version on each daily build. atuin, Codex, Quarto, sesh and tealdeer are release archives with no
signed repository, so they are pinned by tag and SHA-256 and move only when the
`release-tools` pull request is merged (see [Staying up to date](#staying-up-to-date)).

## Per-user setup

- **Dotfiles:** the image carries the programs; their settings live in your home folder,
  which no image update touches. Apply them from your chezmoi repository (a private one
  needs the `gh` sign-in first):
  ```
  gh auth login --hostname github.com --git-protocol https --web
  chezmoi init <github-user>/dotfiles
  chezmoi diff     # review what would change
  chezmoi apply
  ```
  Later: `chezmoi update`.
- **1Password:** sign in, then turn on Settings → Developer → *Use the SSH agent* and
  *Integrate with 1Password CLI*. Git signs commits with `/opt/1Password/op-ssh-sign`
  once the dotfiles are applied again after that file exists.
- **Doom Emacs:** the image has Emacs and the programs the config needs; Doom and the
  config are in your home folder. After the dotfiles are applied (`~/.config/doom`):
  ```
  git clone --depth 1 https://github.com/doomemacs/doomemacs ~/.config/emacs
  ~/.config/emacs/bin/doom install --no-env
  ```
  Mail needs `~/.mbsyncrc`, `~/.msmtprc` and a first `mu init`, which hold account
  details and stay outside Git.
- **Tailscale:** the daemon runs at boot but is signed out. Run `sudo tailscale up` once
  and open the link it prints; `sudo tailscale set --operator=$USER` then lets you run
  `tailscale` without `sudo`.
- **Syncthing:** starts when you log in. Open <http://127.0.0.1:8384> to add devices and
  folders; its settings live in `~/.local/state/syncthing`.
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
  install-macbook-config.sh   installs the kit; /usr/local -> /usr, /etc -> /usr/lib
  build-macbook-kmods.sh      rpmbuilds the specs for the image kernel, installs, verifies
  lib/supported-kernels.sh    reads the kernel series the audio spec accepts
  install-release-tools.sh    atuin, Codex, Quarto, sesh and tealdeer, at the pinned tag and checksum
files/local/release-tools.lock  pinned release tags + SHA-256 (written by the script below)
files/system/                 files every image gets (updates through bootc, Apple Music launcher)
files/system-mbp-2016/        MacBook only: applespi in the initramfs, Wi-Fi pin restore after sleep
files/system-t430/            ThinkPad only (see the README)
recipes/recipe.yml            the MacBook image; recipes/t430.yml the ThinkPad image
recipes/common/               packages, apps and services both recipes include
scripts/sync-upstream.sh      re-vendor upstream (used by CI, or by hand)
scripts/base-image-kernel.sh  kernel version of the base image, from the registry
scripts/supported-base-tag.sh newest base image tag whose kernel the audio driver accepts
scripts/update-release-tools.sh  re-pin the release archives to the latest releases
scripts/ci-propose.sh         CI helper: open/update a pull request and start its test build
```

Differences from upstream's manual install: helpers live in `/usr/sbin` (on Atomic,
`/usr/local` is in `/var` and image updates never reach it); units, udev rules,
modprobe, dracut, logind, sleep, NetworkManager dispatcher and TuneD profile files live
in their `/usr/lib` vendor directories instead of `/etc` (see below); the drivers are built as
kernel-specific kmods at image build time instead of akmods on the laptop; kernel
arguments come from `bootc` kargs.d; the Wi-Fi NVRAM keeps upstream's placeholder MAC
instead of a random one per install. That placeholder is the card's hardware address on
every laptop running the image, but it is not used on the air: NetworkManager's Fedora
default (`wifi.cloned-mac-address=stable-ssid`) generates an address per laptop and per
network, and a random one for scans. A profile set to `wifi.cloned-mac-address permanent`
would use the shared placeholder, so don't set that.

### Changing a setting on the laptop

Everything under `/usr` belongs to the image and is replaced on every update. `/etc`
belongs to the laptop: it is merged on update, and a file you have edited there keeps
your version from then on, ignoring whatever later images ship. So the image keeps its
own configuration out of `/etc` wherever it can. To override one of its files, create a
file with the same name in the matching `/etc` directory (for example
`/etc/udev/rules.d/71-macbook-touchbar-idle.rules`, or a drop-in under
`/etc/systemd/system/<unit>.d/`). `sudo ostree admin config-diff` lists everything in
`/etc` that differs from the image, which is the full list of local changes. Four kit
files still live in `/etc` because nothing reads them from `/usr`: `tuned/ppd.conf`, the
UPower drop-in, the dconf defaults and the Wi-Fi NVRAM. The NVRAM also has a copy in
`/usr/lib/firmware/brcm/`, so Wi-Fi finds it after sleep even on a laptop that is missing
the `firmware_class.path` kernel argument.

## Staying up to date

Three automated checks run daily (`.github/workflows/upstream-watch.yml`), before the
06:00 UTC build. Each opens a pull request with a test build; nothing they find reaches
`:latest` until you merge it.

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

  A frozen `:latest` also stops app and security updates, so the watch offers a way to
  keep building: a `kernel-pin` pull request that sets `image-version` to the newest
  dated base build (`45-YYYYMMDD`) whose kernel is still supported. Merged, daily builds
  resume with current apps on that frozen Fedora base; the base itself gets no updates
  while pinned. Once the moving `45` tag has a supported kernel again, the same branch
  proposes removing the pin.
- **Release tools.** Compares `files/local/release-tools.lock` with the latest atuin, Codex,
  Quarto, sesh and tealdeer releases and opens a `release-tools` pull request with the new tags and
  checksums. Builds download exactly what the lock names and fail on a checksum
  mismatch. By hand: `scripts/update-release-tools.sh`, then review `git diff`.

To sync by hand: `scripts/sync-upstream.sh [ref]`, then review `git diff`. To run one
check now: Actions → upstream-watch → Run workflow, and choose it under *Run one job only*.

**One-time repo setting:** these jobs need permission to open pull requests:
Settings → Actions → General → Workflow permissions → tick *Allow GitHub Actions to
create and approve pull requests*.

## What "switching" means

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
- After that, `sudo bootc upgrade` pulls the newest build: the
  daily rebuilds and any merged upstream-sync PRs.

## After the first boot

```bash
cat /proc/cmdline | tr ' ' '\n' | grep -E 'firmware_class|roamoff'   # both present
modinfo -n snd_hda_codec_cs8409     # .../extra/macbook-cs8409/...
lsmod | grep -E 'apple_(ibridge|touchbar)'
iw phy | grep -E 'Band [12]'        # both bands
for d in /sys/bus/hid/devices/0003:*; do echo "$(basename $d) -> $(readlink $d/driver | xargs -r basename)"; done
systemctl --failed                  # none; two can fail after a fresh install, see Troubleshooting
```

Then check the Touch Bar (keys, Fn, blanks after 5 minutes idle), speakers at low
PipeWire volume, the microphone and Wi-Fi. Test suspend attended, on battery, with
USB-C data devices unplugged, and look for `PM: suspend entry (deep)` in `journalctl -k`.

## Test results

One laptop (MacBookPro13,2, firmware 529.120.1.0.0), 2026-12-29, comparing a fresh
Fedora Silverblue 45 install with this image on the same machine.

| | Stock Silverblue 45 (kernel 7.2.11) | This image (kernel 7.3.10) |
|---|---|---|
| Keyboard, trackpad | Work | Work |
| Touch Bar | Dark, so no Esc or function keys | Works |
| Speakers | Silent | Work |
| Microphone | No input | Works |
| Headphone jack | Silent | Not tested |
| Wi-Fi | 2.4 GHz only | 2.4 and 5 GHz, both still offered after sleep |
| Bluetooth | Works | Controller starts; no device paired yet |
| Camera | Works | Driver loads; not re-tested |
| Screen and keyboard backlight | Work from the GNOME sliders | Not re-tested |
| Sleep (lid closed) | Not tested | Sleeps and wakes |

Notes:

- On stock, the audio codec is detected (`CS8409`, subsystem ID `0x106b3600`) and the
  devices appear in `aplay -l`, but nothing plays or records. The in-kernel driver has no
  Apple amplifier setup.
- On stock, `iw phy | grep Band` lists one band. The firmware offers 5 GHz only when it
  is given the board NVRAM.
- With the Touch Bar dark there is no Esc key. Until the image is applied,
  `gsettings set org.gnome.desktop.input-sources xkb-options "['caps:escape']"` puts Esc
  on Caps Lock.
- After a wake the laptop may be connected on 2.4 GHz even though both bands are listed.
  Roaming is off (`brcmfmac.roamoff=1`), so it stays on the band it joined.

## Troubleshooting

- **Touch Bar boot hang:** at the bootloader, add both
  `rd.driver.blacklist=apple_ibridge,apple_touchbar` and
  `modprobe.blacklist=apple_ibridge,apple_touchbar` for that boot. Or pick the
  previous deployment in the boot menu.
- **Touch Bar dark, modules loaded:** run the HID binding loop from [After the first boot](#after-the-first-boot). If
  `0003:05AC:8600.0002` is bound to `hid-sensor-hub`, the sensor driver has taken the
  Touch Bar interface (this happened on the old Arch setup). The fix there was a
  modprobe.d file blocking `hid_sensor_hub` and `hid_sensor_als`; add it under
  `files/system/usr/lib/modprobe.d/` if it shows up here.
- **5 GHz joins fail after a wake** (both bands listed, connected on 2.4 GHz, and
  connecting to the 5 GHz network is refused, `ASSOC-REJECT status_code=16` in
  `journalctl -t wpa_supplicant`): a sleep on battery cuts the Wi-Fi chip's power, which
  clears bit 4 of its `chipcontrol` register, which Apple's firmware sets at boot. 5 GHz
  then receives but cannot transmit until a reboot. On AC the chip keeps power.
  `/usr/libexec/wifi-fem` sets the bit again on every wake, before the sleep hook binds
  the Wi-Fi driver; `journalctl -t wifi-fem` shows a `before:` and `after:` pair after a
  battery sleep and `bit 4 already set` after one on AC. Linux does this itself from
  commit `dab5da625c6c` on; once the image's kernel has it, the script can go. If it
  logs an error instead, run `sudo /usr/libexec/wifi-fem` by hand.
  Measured 2026-12-31 on this laptop; the values match the MacBookPro13,3's in
  [macbookpro13-3-linux](https://github.com/noahprundeanu/macbookpro13-3-linux), where
  the script comes from. Driver reloads, PCI resets and regulatory changes do not help.
- **Kernel arguments missing** (the first check under *After the first boot* prints
  nothing): the laptop was switched with `rpm-ostree rebase`, which skips them, and
  `bootc` only applies arguments that change between images, so later upgrades won't add
  them. Add them once and reboot:
  ```
  sudo rpm-ostree kargs --append-if-missing=firmware_class.path=/etc/firmware/macbook-wifi --append-if-missing=brcmfmac.roamoff=1
  ```
- **5 GHz gone after sleep** (`iw phy | grep Band` shows one band): the Wi-Fi rebind on
  wake found no NVRAM. Images from before the `/usr/lib/firmware` copy depend on the
  `firmware_class.path` argument for this; see the entry above, or upgrade.
- **`systemd-remount-fs.service` fails on every boot** (`mount: /: fsconfig() failed:
  overlay: No changes allowed in reconfigure`): the installer wrote a `/` line with btrfs
  options into `/etc/fstab`, but `/` is a composefs overlay, which rejects them. The root
  filesystem is mounted from the kernel command line, so the line is not needed. Comment
  it out (leave `/boot`, `/boot/efi`, `/home` and `/var`), then:
  ```
  sudo systemctl daemon-reload && sudo systemctl restart systemd-remount-fs.service
  ```
  The same line is why mount tools hint that systemd still uses the old fstab: `bootc`
  rewrites it at each boot to add `ro`.
- **`bootloader-update.service` fails on every boot** (``bootupctl: Loading saved state:
  missing field `rpm_evr` ``): the installer's bootupd saved the bootloader package
  versions in `/boot/bootupd-state.json` under `evr`; the image's bootupd reads `rpm_evr`.
  Rename the field and run the unit again:
  ```
  sudo mount -o remount,rw /boot
  sudo cp -a /boot/bootupd-state.json /boot/bootupd-state.json.bak
  sudo sed -i 's/"evr":/"rpm_evr":/g' /boot/bootupd-state.json
  sudo mount -o remount,ro /boot
  sudo systemctl restart bootloader-update.service
  ```
- **Btrfs compression is off** (`findmnt -t btrfs -no TARGET,OPTIONS` shows no
  `compress=`): the installer asks for `compress=zstd:1` in `/etc/fstab`, but the
  filesystem is first mounted from the `rootflags` kernel argument, which doesn't have it,
  and that mount decides. Turn it on now, and for later boots:
  ```
  sudo mount -o remount,compress=zstd:1 /var
  sudo rpm-ostree kargs --delete=rootflags=subvol=root --append=rootflags=subvol=root,compress=zstd:1
  ```
  Only new writes are compressed; `sudo btrfs filesystem defragment -r -czstd /var/home`
  compresses existing files.
- **Don't** live-unbind the iBridge, reload `snd_hda_codec_cs8409`, or rebind the HDA
  controller after sleep: see upstream's safety rules.
- **No sound after an update:** check `modinfo -n snd_hda_codec_cs8409` points into `extra/`.

## Verification

These images are signed with [Sigstore](https://www.sigstore.dev/)'s [cosign](https://github.com/sigstore/cosign). You can verify the signature by downloading the `cosign.pub` file from this repo and running the following command:

```bash
cosign verify --key cosign.pub ghcr.io/greggagnon/mbp-2016
```
