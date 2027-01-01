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

## Install

1. Install **Fedora Silverblue 45** normally. Leave Apple's partitions (EFI p1, macOS/T1
   recovery p2) untouched. Stock Wi-Fi may not work yet, so have USB Ethernet or phone
   tethering ready.
2. Switch to this image twice: first unsigned, to get the signing key, then signed.
   ```
   sudo bootc switch ghcr.io/greggagnon/mbp-2016:latest
   systemctl reboot
   sudo bootc switch --enforce-container-sigpolicy ghcr.io/greggagnon/mbp-2016:latest
   systemctl reboot
   ```
3. Update with `sudo bootc upgrade`. Automatic updates stage the new image, which takes
   effect at the next reboot.

Use `bootc`, not `rpm-ostree rebase` or `rpm-ostree upgrade`: only `bootc` applies the
image's kernel arguments, and without them 5 GHz Wi-Fi is lost after the first sleep.

Then run the checks in
[After the first boot](docs/DETAILS.md#after-the-first-boot), and sign in to the apps
that need it ([Per-user setup](docs/DETAILS.md#per-user-setup): dotfiles, 1Password,
Doom Emacs, Tailscale, Syncthing).

## What else is in the image

Claude Code and Claude Desktop, ChatGPT and Codex, Ghostty, Google Chrome with an Apple
Music launcher, 1Password, Tailscale, Syncthing, R, Quarto, Neovim, Emacs with what Doom
needs, and a zsh/tmux command-line set. Apps update with the image. The
[full list and its sources](docs/DETAILS.md#software) is in the details.

## ThinkPad T430s image

The same software, without the Mac drivers, is also built for my ThinkPad T430s as
`ghcr.io/greggagnon/t430` (`recipes/t430.yml`). Both recipes include the package, app and
service lists in `recipes/common/`. What the ThinkPad adds, taken from its NixOS
configuration:

| Area | How |
|---|---|
| Sleep | `mem_sleep_default=s2idle`: deep (S3) resume is unreliable on this machine |
| Battery | `thinkpad-battery-thresholds.service` keeps the charge between 75% and 80% |
| Power | Wi-Fi and Intel HDA audio power saving; the lid suspends on battery and on AC |
| Terminal | foot (Ghostty needs OpenGL 4.3, the HD 4000 graphics stop at 4.2) |

Install it the same way as above, with `t430` in place of `mbp-2016`. Nothing in it is
built against the kernel, so Secure Boot can stay on with Fedora's own keys.

## Credit

The drivers and configuration are vendored from
**[rcarmo/fedora-silverblue-macbook](https://github.com/rcarmo/fedora-silverblue-macbook)**,
which builds on [AJ-dev-i60/t1-touchbar](https://github.com/AJ-dev-i60/t1-touchbar),
[davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) and
[kernel bug 193121](https://bugzilla.kernel.org/show_bug.cgi?id=193121). Driver sources
are GPL-2.0; upstream's scripts are MIT (`files/upstream/rcarmo/LICENSE`).

## More

[docs/DETAILS.md](docs/DETAILS.md) has the rest:

- [Software](docs/DETAILS.md#software) and [per-user setup](docs/DETAILS.md#per-user-setup)
- [Where the hardware support comes from](docs/DETAILS.md#where-the-hardware-support-comes-from), the repository layout, and how to override a setting on the laptop
- [Staying up to date](docs/DETAILS.md#staying-up-to-date): the daily upstream, kernel and release checks
- [What "switching" means](docs/DETAILS.md#what-switching-means)
- [Test results](docs/DETAILS.md#test-results) against stock Silverblue
- [Troubleshooting](docs/DETAILS.md#troubleshooting)
- [Verifying the image signature](docs/DETAILS.md#verification)
