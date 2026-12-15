# Contributing

**Version:** 1.2.0

## Build

```bash
brew install openvpn
./build.sh
```

Requires a Swift 5.9+ toolchain. The package builds in Swift 5 language mode.

## Project layout

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Testing without a VPN provider

Use two local OpenVPN instances in peer-to-peer mode with self-signed certificates and `peer-fingerprint` (OpenVPN 2.6+): run the server with `--dev null` (no root needed), and import a client `.ovpn` that points at `127.0.0.1`. Then:

```bash
Burrow.app/Contents/MacOS/Burrow --import client.ovpn --connect client --disconnect-after 10
```

UI states can be rendered without a connection: `Burrow --snapshot /tmp/shots connected` (modes: `idle`, `connecting`, `connected`, `failed`, `glyphs`).

## Icon

Edit `tools/make_icon.swift`, run `swift tools/make_icon.swift "$(pwd)"`, and commit `Resources/AppIcon.icns`.

## Versioning and releases

Burrow uses [Semantic Versioning](https://semver.org). The version lives in `VERSION`; `build.sh` stamps it into the app bundle.

- **PATCH**: bug fixes and documentation corrections.
- **MINOR**: new backward-compatible features.
- **MAJOR**: breaking changes (changed launch flags, config storage layout, or behaviour users rely on).

To release: move `[Unreleased]` notes in `CHANGELOG.md` under a new dated heading, update `VERSION`, the version line in `README.md` and the docs headers, commit, and tag `vX.Y.Z`.

## License

Burrow is licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE) and also offered under a [commercial license](COMMERCIAL.md). By submitting a contribution you certify you have the right to do so and grant the maintainer a perpetual, worldwide, irrevocable, royalty-free license to use, modify, sublicense and relicense it, including under commercial terms.
