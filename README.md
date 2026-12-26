![GitHub Downloads (all assets, all releases)](https://img.shields.io/github/downloads/gaofengnan/rustdesk-debian/total)
![GitHub Downloads (all assets, latest release)](https://img.shields.io/github/downloads/gaofengnan/rustdesk-debian/latest/total)
![GitHub Release](https://img.shields.io/github/v/release/gaofengnan/rustdesk-debian)
![GitHub Release Date](https://img.shields.io/github/release-date/gaofengnan/rustdesk-debian)

<h1>
   <p align="center">
     <a href="https://rustdesk.com"><img src="https://github.com/gaofengnan/rustdesk-debian/blob/main/rustdesk-logo.svg" alt="RustDesk Logo" width="128" style="margin-right: 20px"></a>
     <a href="https://www.debian.org/"><img src="https://github.com/gaofengnan/rustdesk-debian/blob/main/debian-logo.png" alt="Debian Logo" width="104" style="margin-left: 20px"></a>
     <br>RustDesk for Debian
   </p>
</h1>
<p align="center">
 An open-source remote desktop application designed for self-hosting, as an alternative to TeamViewer.
</p>

# RustDesk for Debian

> Fork of [dariogriffo/rustdesk-debian](https://github.com/dariogriffo/rustdesk-debian) (MIT); the original packaging is by Dario Griffo. Served at [deb.gaofn.xyz](https://deb.gaofn.xyz) for Debian 12 (bookworm) and 13 (trixie).

This repository contains build scripts to produce the _unofficial_ Debian and
Ubuntu packages (.deb) for [RustDesk](https://github.com/rustdesk/rustdesk/)
hosted at [deb.gaofn.xyz](https://deb.gaofn.xyz)

This is the RustDesk **client** (the desktop app). The self-hosted ID/relay
server, [rustdesk-server](https://github.com/rustdesk/rustdesk-server), is a
separate project and is not packaged here.

The package and the command are both called `rustdesk`. Launch it from the
application menu, or run `rustdesk`.

Currently supported distros are:
- Debian Bookworm (v12), Trixie (v13), Forky (v14), Sid
- Ubuntu Jammy (22.04), Noble (24.04), Questing (25.10), Resolute (26.04), Stonking (26.10)

Supported architectures:
- amd64 (x86_64) - All distributions
- arm64 (aarch64) - All distributions
- riscv64 - Trixie, Noble, Questing and Resolute

Upstream builds its riscv64 release on Ubuntu 24.04 (glibc 2.38, GCC 13) and
links it against the system's libsodium 23, so it does not run on Bookworm or
Jammy (too old) nor on Forky, Sid or Stonking (they have moved to libsodium 26).
Upstream's only armv7 package is the legacy Sciter UI, which bundles the proprietary Sciter library, so there is no
armhf package; there are no i386 or armel builds upstream either.

## What the package contains

One package per architecture is built and shared by every suite
(`rustdesk_<version>-<build>~griffo_<arch>.deb`). It repackages upstream's
own Flutter `.deb` and keeps its package name and file layout, so it upgrades
an existing install of upstream's `.deb` in place (`<ver>-1~griffo` sorts
above upstream's `<ver>`):

- `/usr/share/rustdesk`: the app, its Flutter libraries and assets
- `/usr/lib/rustdesk/libdrmtap.so.0`: the DRM screen-capture library
- `/usr/bin/rustdesk`: symlink to `/usr/share/rustdesk/rustdesk`
- `/usr/share/applications/rustdesk.desktop` and `rustdesk-link.desktop`
  (the `rustdesk://` link handler), icons in `hicolor`
- `/usr/lib/systemd/system/rustdesk.service`

Upstream's postinst creates the `/usr/bin` link and copies the unit at install
time; here they are package files with the same paths and contents (the unit
gets the absolute `/usr/bin/pkill` path, as upstream's postinst does).

The dependencies were measured on upstream's binaries, including the libraries
RustDesk loads at runtime (libxdo, VA-API, PulseAudio, GStreamer and its
PipeWire plugin), and declared so they resolve on every supported suite.

## The rustdesk service (read this)

The package installs the `rustdesk` systemd service but, **unlike upstream's
own package, does not enable or start it**. Without it RustDesk works for
attended sessions: while the app is open it shows your ID and password, and
you accept each incoming connection on screen. You can also connect to other
machines as usual.

The service runs `rustdesk --service` **as root**, starts RustDesk's
background server in each graphical session, including the login screen, and
lets the machine be reached without anyone at the keyboard (unattended
access, once you set a permanent password). To turn it on, once:

```sh
sudo systemctl enable --now rustdesk
```

and `sudo systemctl disable --now rustdesk` turns it off again. Upgrades keep
your choice: an enabled service stays enabled and is restarted, a disabled
one stays off.

Installing this package over upstream's own `.deb` keeps the service
enabled: upstream's package enables it on every install and upgrade, and its
removal script disables it during the switch before this package can see
whether you had turned it off, so it is put back as upstream left it rather
than silently cutting off a machine that may be reached remotely. Run the
`disable` command above if you don't want it.

Removing the package stops the service. Purging it also deletes the service's
configuration in `/root/.config/rustdesk` (its ID, keys, permanent password
and server settings), as upstream's package does. Each user's own
`~/.config/rustdesk` is left alone.

## Network and servers

Out of the box RustDesk uses RustDesk's **public ID/rendezvous and relay
servers** (`rs-ny.rustdesk.com`) to find peers and, when a direct
connection fails, to relay the encrypted session. To use your own
[self-hosted server](https://rustdesk.com/docs/en/self-host/), open
**Settings → Network → ID/Relay server** and enter your ID server, relay
server and the server's public key (`id_ed25519.pub`).

On startup the app asks `api.rustdesk.com` whether a newer version exists
(sending its version, OS, architecture and a device fingerprint). On Linux it
only shows a *Download* card linking to rustdesk.com; it never downloads or
installs anything itself. Updates come through apt; you can switch the check
off in **Settings → General → Check for software update on startup**.

## X11 and Wayland

X11 sessions are fully supported, including unattended access and the login
screen. On Wayland, RustDesk captures the screen through the desktop's
screen-sharing portal (xdg-desktop-portal and PipeWire), which upstream
still calls experimental: each incoming session has to be accepted on the
remote screen. For unattended access on Wayland, and to reach a Wayland login
screen, RustDesk 1.5 offers an optional *DRM screen capture* mode (the app
shows an *Enable* card when it applies); otherwise use an X11 session. See
upstream's [Linux notes](https://rustdesk.com/docs/en/client/linux/).

This is an unofficial community project to provide a package that's easy to
install on Debian. If you're looking for the RustDesk source code, see
[RustDesk](https://github.com/rustdesk/rustdesk/).

## Install/Update

### The Debian way

```sh
sudo install -d -m 0755 /etc/apt/keyrings
sudo curl -fsSL https://deb.gaofn.xyz/deb.gaofn.xyz.gpg -o /etc/apt/keyrings/deb.gaofn.xyz.gpg
sudo curl -fsSL https://deb.gaofn.xyz/deb.gaofn.xyz.sources -o /etc/apt/sources.list.d/deb.gaofn.xyz.sources
# Debian 12 (bookworm): fetch deb.gaofn.xyz-bookworm.sources instead
sudo apt update
sudo apt install -y rustdesk
```

### Manual Installation

1. Download the .deb package for your architecture from
   the [Releases](https://github.com/gaofengnan/rustdesk-debian/releases) page.
2. Install it with apt, so the dependencies are pulled in.

```sh
sudo apt install ./<filename>.deb
```
## Updating

To update to a new version, just follow any of the installation methods above. There's no need to uninstall the old version; it will be updated correctly.

## Source

RustDesk is licensed under the AGPL-3.0. Each release here carries the
complete source as `rustdesk_<version>.orig.tar.gz`: upstream's tree at the
release tag, plus the `hbb_common` submodule and the pinned `libdrmtap`
commit its release build uses. `debian/copyright` lists the bundled
third-party code.

## Building

### Build for single architecture
```sh
./build.sh <rustdesk_version> <build_version> <architecture>
# Example: ./build.sh 1.5.5 1 arm64
```

### Build for all architectures
```sh
./build.sh <rustdesk_version> <build_version> all
# Example: ./build.sh 1.5.5 1 all
```

## Roadmap

- [x] Produce a .deb package on GitHub Releases
- [x] Set up a debian mirror for easier updates
- [x] Multi-architecture support (amd64, arm64, riscv64)

## Disclaimer

- This repo is not open for issues related to RustDesk. This repo is only for _unofficial_ Debian packaging.
