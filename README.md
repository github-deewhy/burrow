# Burrow

![version](https://img.shields.io/badge/version-1.2.0-5b4bf5) ![platform](https://img.shields.io/badge/macOS-13%2B-lightgrey) ![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial-blue)

**Version:** 1.2.0

A small, native macOS menu-bar client for OpenVPN, written in Swift. Think Tunnelblick, stripped to the essentials, with a modern SwiftUI popover, live connection stats and an animated menu-bar icon.

## Features

- **Import `.ovpn` configs**, including the files they reference (`ca`, `cert`, `key`, `tls-auth`, `tls-crypt`, `pkcs12`, …).
- **Connect / disconnect** via the `openvpn` binary. You enter your Mac password **once** (one-time setup); after that connecting and disconnecting never ask again.
- **Live status** from OpenVPN's localhost management interface: connection stage, uptime, VPN address, server address, traffic totals and rates.
- **Tunnelblick-style tooltip**: hover the menu-bar icon for state, addresses, uptime and traffic.
- **Animated menu-bar icon**: hollow rings when idle, a ring with a solid light when connected, rings streaming inward while connecting.
- **Live log window** with colour-coded lines.
- **Credentials in the macOS Keychain**, with no per-connect or per-rebuild Keychain prompts; nothing is written to disk.
- **Dependency check**: if OpenVPN is missing, Burrow says so and offers to install it with Homebrew.

## Requirements

- macOS 13 or later (developed and tested on Apple silicon, macOS 27).
- OpenVPN: `brew install openvpn` (Burrow looks in `/opt/homebrew/{sbin,bin}` and `/usr/local/{sbin,bin}`). OpenVPN is not bundled; if it is missing, the popover shows a banner with an **Install with Homebrew** button.
- To build: Swift 5.9+ toolchain (Xcode or Command Line Tools).

## Build and run

```bash
./build.sh        # produces ./Burrow.app (release build, ad-hoc signed)
open Burrow.app
```

Click the tunnel icon in the menu bar. On first use Burrow asks for your Mac password once to set up VPN access (see [One-time setup](docs/USAGE.md#one-time-setup)). See [docs/USAGE.md](docs/USAGE.md) for a walkthrough.

## Documentation

| Document | What it covers |
|---|---|
| [docs/USAGE.md](docs/USAGE.md) | Importing, connecting, credentials, the log, launch flags |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How it works: process launch, management protocol, state machine, UI |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common failures and fixes |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Building, project layout, versioning rules |
| [CHANGELOG.md](CHANGELOG.md) | Release history |

## Known limitations

- **Security model.** After one-time setup, Burrow runs OpenVPN as root from a root-owned copy of OpenVPN and root-owned copies of your configs, and a narrow `sudoers` rule lets **your user only** start and stop it without a password. Configs containing options that run programs (`up`, `down`, `plugin`, `client-connect`, …) are refused. If you choose **Not Now** at setup, Burrow falls back to the password prompt on every connect and the old, weaker model (configs read as root from a user-writable folder). See [Architecture](docs/ARCHITECTURE.md#password-free-helper).
- **No session adoption.** If Burrow quits or crashes while connected, the `openvpn` process keeps running and the new Burrow instance cannot manage it. Quitting from Burrow's own menu disconnects first. See [Troubleshooting](docs/TROUBLESHOOTING.md#an-openvpn-process-is-still-running).
- **One tunnel at a time.**
- **Not notarized.** The app is ad-hoc signed; macOS may ask you to confirm it on first launch.
- **Keychain trade-off.** Saved logins are stored without a per-app allow-list so macOS never prompts. They stay encrypted in your login keychain, but any program running as you can read them.
- **Verification status.** Connect, disconnect, state tracking and the tooltip data were tested against a loopback OpenVPN server and a real server, including the helper install and password-free connect/disconnect. Not covered by automated checks: the helper's uninstall and refusal paths, importing a config after setup, the first-launch setup dialog, the Homebrew install button, the "kill via pidfile" fallback, and mouse interaction with the popover (hover, context menu, import dialog).

## Versioning

Burrow follows [Semantic Versioning](https://semver.org). The version lives in the [`VERSION`](VERSION) file and is stamped into the app bundle by `build.sh`. Breaking changes bump the MAJOR number.

## Installing

Download `Burrow-1.2.0-macos.zip` from the [Releases](https://github.com/github-deewhy/burrow/releases) page, unzip, and drag `Burrow.app` to Applications. Burrow is not notarized by Apple, so the first time macOS may say it can't be opened: right-click the app, choose **Open**, and confirm once.

## License

Burrow is **free for individuals** and **paid for businesses**.

- Personal, hobby, educational and non-commercial use: free under the [PolyForm Noncommercial License 1.0.0](LICENSE).
- Business or for-profit use: requires a commercial license, **$25 per seat per year** (5-seat minimum). See [COMMERCIAL.md](COMMERCIAL.md).
