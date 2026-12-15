# mStat

**A lightweight, customizable system monitor for the macOS menu bar.**
CPU, GPU, memory, disk, network, temperatures and fan speed at a glance, with detailed panels one click away.
Inspired by iStat Menus, free and open source.

> The interface is in French for now; English localization is on the roadmap.

[![Latest release](https://img.shields.io/github/v/release/sacharoussigne/mStat-menu)](https://github.com/sacharoussigne/mStat-menu/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%2B-black)

<!--
Screenshots: add images to docs/images/ and uncomment.
![Menu bar](docs/images/menubar.png)
![Panels](docs/images/panels.png)
![Settings](docs/images/settings.png)
-->

## Features

- **Menu bar items** for CPU & GPU, memory, disk, network and sensors (temperatures + fan).
- **Detailed panels**: usage history, per-core rings (efficiency / performance cores), GPU load,
  memory pressure and breakdown, disk volumes and read/write activity, network rates, Wi-Fi signal,
  IP addresses, every SMC temperature sensor, fan speed, and top processes.
- **Fully customizable**: build each menu bar item from elements (label, icon, value, bar,
  vertical bar, history graph, per-core graph, ring, rates), reorder them by drag and drop,
  show / hide / reorder panel sections, reorder modules.
- **Fan control**: rules that speed fans up from the sensor of your choice, with several tiers each
  (steps or smooth curve, 3 °C hysteresis). The fan follows the most demanding rule and never runs
  slower than macOS would; above 95 °C on the CPU it goes to maximum.
- **Fan calibration**: an assistant listens to the room, heats the chip on purpose and tries several fan
  speeds, then builds the quietest rule that keeps your target temperature. Re-run later, it compares with
  the first calibration and tells when the Mac needs dusting or new thermal paste.
- **Themes**: eight color themes, colored or monochrome menu bar, per-module and per-element colors,
  light / dark / automatic panels.
- **Light on resources**: about 1 % CPU at idle. Data that nothing displays is not collected at all
  (no SMC reads if no temperature is shown, no GPU or network sampling if hidden, and so on).
- **Automatic updates** from GitHub releases, signed and verified before install.

## Install

Requirements: a Mac with **Apple Silicon (M1 or later)** and **macOS 14 Sonoma or later**.

### Option 1: one-line install (recommended)

```sh
curl -fsSL https://raw.githubusercontent.com/sacharoussigne/mStat-menu/main/scripts/install.sh | sh
```

The script downloads the latest release, checks its checksum, installs `mStat.app` into
`/Applications` and opens it. Read it first if you like: [`scripts/install.sh`](scripts/install.sh).

### Option 2: download the app

1. Download `mStat-x.y.z.zip` from the [latest release](https://github.com/sacharoussigne/mStat-menu/releases/latest).
2. Unzip it and move `mStat.app` to your **Applications** folder.
3. Open it. mStat is not notarized by Apple, so the first launch is blocked:
   open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
   Or, in Terminal:
   ```sh
   xattr -dr com.apple.quarantine /Applications/mStat.app
   ```

### Option 3: build from source

Needs the Xcode Command Line Tools (`xcode-select --install`) with Swift 6.

```sh
git clone https://github.com/sacharoussigne/mStat-menu.git
cd mStat-menu
./scripts/bundle.sh
open build/mStat.app
```

To start mStat at login: **Réglages › Général › Lancer à l'ouverture de session**.

## Usage

- **Click** a menu bar item to open its detail panel.
- **Right-click** an item for *Personnaliser…* (customize), *Réglages…* (settings), updates and *Quitter*.
- **⌘,** in an open panel opens the settings on that module.
- In **Réglages** (settings), each module has a page: turn it on or off, edit its menu bar item
  (click an element to change it, drag to move it, **+** to add one), choose which panel sections
  are shown and their order, and override theme colors. The **Thèmes** page switches color themes.

## Updates

mStat checks `latest.json` of the latest GitHub release 10 seconds after launch and then every 6 hours.
When a new version exists, the right-click menu, the panels and **Réglages › Général** offer it;
nothing is installed until you click **Installer et relancer**.
Each release archive is signed with an Ed25519 key: the app refuses any archive whose signature or
checksum does not match. Automatic checks can be turned off in **Réglages › Général**.

## Privacy

- No analytics, no telemetry, no account.
- The only automatic network request is the update check to GitHub (can be disabled).
- The public IP address is fetched from `api.ipify.org` only when you click *Afficher l'IP publique*.
- Fan control uses a small system service (`/Library/PrivilegedHelperTools/io.github.sacharoussigne.mstat.helper`),
  installed only when you click *Installer* in **Réglages › Ventilateurs**. It accepts commands only from mStat
  signed with the same certificate, and gives the fans back to macOS when mStat quits or stops answering for 10 s.
  Remove it from the same page or with `scripts/uninstall-helper.sh`.
- The microphone is used only during a fan calibration you start, to measure noise levels. No audio is
  recorded or sent; only levels relative to the room are kept in the calibration history
  (`~/Library/Application Support/mStat/calibrations.json`).
- macOS hides the Wi-Fi network name unless the app has location permission; mStat asks for it
  only when you click *Afficher le nom*, and uses it for nothing else.

## How it works

| Data | Source |
|---|---|
| CPU usage | `host_processor_info` |
| Memory | `host_statistics64`, `vm.swapusage`, `kern.memorystatus_level` |
| Disk | volume resource values, `IOBlockStorageDriver` statistics |
| GPU | `IOAccelerator` performance statistics |
| Network | `ifmibdata` 64-bit counters, CoreWLAN, SystemConfiguration |
| Temperatures, fans | Apple SMC through IOKit (reads without root) |
| Fan control | SMC writes (`Ftst`, `F0Md`, `F0Tg`) by the root helper over XPC |
| Processes | `proc_pid_rusage` |

## Development

```sh
./scripts/test.sh        # unit tests (also works with Command Line Tools only)
swift run mstat-dump     # print every metric once
swift run mstat-dump bench   # cost of each collector
./scripts/bundle.sh      # build build/mStat.app
```

| Target | Role |
|---|---|
| `MStatCore` | collectors (CPU, memory, disk, GPU, network, SMC, processes) and update verification |
| `MStatLayout` | user layout model, element catalog, themes model, `SamplingNeeds` (pure Swift, tested) |
| `MStatApp` | AppKit status items, SwiftUI panels and settings, updater |
| `CPrivate` | declarations for the private IOKit HID temperature API |
| `mstat-dump` | debug command line tool |
| `mstat-fan-helper` | root LaunchDaemon that writes fan speeds to the SMC |

### Releasing (maintainers)

One-time setup: `scripts/signing-cert.sh` (stable code signing identity) and the update key
`swift scripts/release-keys.swift keygen ~/.mstat-release/updater.key` (its public key must match
`UpdateVerifier.releasePublicKey`). Then:

```sh
scripts/release.sh            # patch release; also: minor, major, or x.y.z
DRY_RUN=1 scripts/release.sh  # build and sign without publishing
```

## Roadmap

- English localization.
- More panels (battery, power).

## Contributing

Issues and pull requests are welcome. Please run `./scripts/test.sh` before opening a pull request.

## License

[MIT](LICENSE) © sacharoussigne. You can use, modify and redistribute mStat freely,
as long as the copyright notice is kept.
