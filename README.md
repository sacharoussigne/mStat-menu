# mStat

A small menu bar monitor for Apple Silicon Macs, in the spirit of iStat Menus.
It shows five items in the menu bar (CPU, RAM, SSD, network, temperature + fan) and opens a detail panel on click.

## Build and run

```sh
./scripts/bundle.sh          # builds build/mStat.app (release, ad-hoc signed)
open build/mStat.app
./scripts/test.sh            # unit tests (works with Command Line Tools only)
swift run mstat-dump         # prints every metric once, for debugging
```

Settings (gear icon in any panel) has one page per module:
- turn the module on or off;
- build its menu bar item from elements (label, icon, value, bar, vertical bar, history, cores, ring, rates):
  "+" adds one, click an element to edit or remove it, drag to reorder;
- show, hide and reorder the cards of its detail panel.

Module order in the sidebar is the menu bar order. The layout is saved as JSON in the `layout.v1` default.
Only data that a visible element or card uses is collected (see `SamplingNeeds`): hiding the sensors module
and every temperature element stops SMC reads entirely.

## Layout

- `Sources/MStatCore`: monitors without UI (CPU ticks, VM stats, disk I/O, SMC reader, processes).
- `Sources/MStatLayout`: user layout model, element catalog and `SamplingNeeds` (pure Swift, tested).
- `Sources/MStatApp`: AppKit status items + SwiftUI panels and settings.
- `Sources/CPrivate`: declarations for the private IOKit HID temperature API.
- `Sources/mstat-dump`: debug CLI.

## Notes on sensors (MacBook Pro M4, Mac16,1)

- SMC is read through the `AppleSMC` IOKit service; no root needed for reading.
- Temperature keys are discovered at start (type `flt `, plausible value), grouped by prefix:
  `Tp` performance cores, `Te` efficiency cores, `Tg` GPU, `TH` SSD, `TB` battery, `TW` Wi-Fi.
- Fan keys: `FNum` count, `F0Ac` actual RPM, `F0Mn`/`F0Mx` limits, `F0Tg` target, `F0Md` mode (1 = manual).

## Notes on network

- Byte counters come from `net.link.generic.ifdata` (`ifmibdata`): `NET_RT_IFLIST2` and `getifaddrs`
  return values truncated to 32 bits on recent macOS. Only `en*` interfaces are counted, so VPN tunnels
  do not double the traffic.
- The public IP is fetched from api.ipify.org only when the user clicks the button.
- macOS hides the Wi-Fi name without location permission; the panel asks for it on demand.
  The app is ad-hoc signed, so macOS may ask again after each rebuild.

## Next step: fan control

Writing `F0Md`/`F0Tg` needs root. Plan: a LaunchDaemon helper installed with sudo,
an IPC channel from the app, rules like "if sensor X > N °C then fan at R RPM",
and a safety rule that always restores automatic mode on quit, crash or sensor failure.
