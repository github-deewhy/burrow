# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.2.0] - 2026-12-15

### Changed
- **Licensing:** future releases are licensed under the PolyForm Noncommercial License 1.0.0 (free for individuals, commercial license required for business use, see COMMERCIAL.md).

### Added
- Old-session check: before connecting, Burrow detects an OpenVPN session from an earlier Burrow that is still running (for example after a crash or force-quit) and offers to stop it. Many servers silently ignore a second login while the first is active, which otherwise shows up as a 60-second TLS timeout. Sessions from the password-free helper are stopped without a password; older sessions started with the password prompt need one administrator approval.

## [1.1.0] - 2026-12-15

### Added
- One-time setup: a single Mac password prompt installs a per-user privileged helper, after which connecting, disconnecting and importing configurations never ask for a password. Includes a root-owned copy of OpenVPN, protected copies of configurations and a narrow `sudoers` rule for your user only. **Set Up VPN Access…** / **Remove VPN Access…** in the popover's **…** menu.
- Configuration validation: configurations that contain options able to run programs as root are refused in password-free mode, with the option named; you can still connect with the password prompt.
- Requirements banner: if OpenVPN is missing, the popover says so and offers **Install with Homebrew**.
- First-launch setup offer.

### Changed
- Saved logins now use the Keychain service `com.burrow.login`, stored without a per-app allow-list, so macOS never asks for Keychain access (including after rebuilds). **Action needed:** enter your VPN login once more after upgrading; the old `com.burrow.vpn` item is no longer used and can be deleted in Keychain Access.
- The app is signed with a fixed designated requirement so its identity is stable across rebuilds.
- Choosing **Not Now** at setup keeps the previous per-connect password prompt.

### Fixed
- Repeated Keychain "wants to use your confidential information" prompts after rebuilds.

## [1.0.0] - 2026-12-15

First stable release: Burrow is in everyday use, and the launch flags and on-disk layout (`~/Library/Application Support/Burrow`) are now covered by SemVer.

### Added
- New popover interface: status card with animated orb, one-click Connect/Disconnect, live stat tiles (duration, VPN address, download and upload with rates) and a configuration list with login status.
- Tunnelblick-style tooltip on the menu-bar icon: state, config, VPN and server addresses, uptime and traffic.
- Animated menu-bar icon: rings stream inward while connecting; distinct idle, connected and error glyphs.
- Bespoke app icon (a burrow in perspective, glowing at its end), generated reproducibly by `tools/make_icon.swift`.
- Friendly connection stages ("Authenticating", "Receiving configuration", …) and an "awaiting administrator approval" stage.
- Restyled log window with colour-coded lines and a status header.
- Launch flags for scripting and testing: `--import <file>`, `--connect <name>`, `--disconnect-after <seconds>`, `--show-popover`, `--snapshot <dir> <mode>`.
- `VERSION` file as the single source of truth for the app version, shown in the popover footer.
- Documentation set: README, usage guide, architecture notes, troubleshooting, contributing guide.

### Changed
- The `MenuBarExtra` menu is replaced by a native status item with a SwiftUI popover (needed for tooltips and live stats). The log window is now an AppKit window.
- `build.sh` now embeds the app icon and stamps the version and build number into `Info.plist`.
- The openvpn log file is created readable so Burrow can show it after a failed start.

### Fixed
- Keychain is no longer read while rendering the configuration list.

## [0.1.0] - 2026-12-15

### Added
- Menu-bar OpenVPN client: import `.ovpn` configs with their referenced files, connect and disconnect via `openvpn` launched with administrator rights (`osascript`).
- Status, log, credential requests and shutdown through the password-protected localhost management interface.
- Live log viewer.
- Credentials stored in the macOS Keychain, requested over the management interface so they never touch disk.
- `build.sh` producing `Burrow.app`; licence.

[Unreleased]: https://github.com/github-deewhy/burrow/compare/v1.2.0...HEAD
[1.2.0]: https://github.com/github-deewhy/burrow/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/github-deewhy/burrow/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/github-deewhy/burrow/compare/v0.1.0...v1.0.0
[0.1.0]: https://github.com/github-deewhy/burrow/releases/tag/v0.1.0
