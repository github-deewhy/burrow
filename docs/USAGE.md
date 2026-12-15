# Using Burrow

**Version:** 1.2.0

## The menu-bar icon

| Icon | Meaning |
|---|---|
| Two hollow rings | Not connected |
| Rings flowing inward | Connecting or disconnecting |
| Ring with a solid light | Connected |
| Ring with an exclamation mark | Last connection failed |

Hover the icon for a tooltip with the current state, VPN and server addresses, uptime and traffic. Click it to open the popover.

## Importing a configuration

1. Open the popover and choose **Import** (or **Import Configuration…** on an empty list).
2. Pick one or more `.ovpn` (or `.conf`) files.

Burrow copies each config into `~/Library/Application Support/Burrow/configs/<name>/` together with the files it references (`ca`, `cert`, `key`, `dh`, `pkcs12`, `tls-auth`, `tls-crypt`, `tls-crypt-v2`, `crl-verify`, `extra-certs`, `secret`, `askpass`, `auth-user-pass <file>`, `http-proxy-user-pass`). Relative paths are preserved; absolute paths are flattened into the config folder. Missing referenced files are reported as warnings in the log. Your originals are never modified.

## One-time setup

The first time you launch Burrow (or connect without having set up), it shows **One-time setup**. Choose **Continue** and enter your Mac password **once**. Burrow then installs a small helper so that connecting and disconnecting never ask for a password again. See [Architecture](ARCHITECTURE.md#password-free-helper) for exactly what is installed.

- **Not Now** keeps the old behaviour: a Mac password prompt on every connect. Burrow does not ask again until you relaunch it.
- Importing or changing a configuration after setup needs no password.
- Some configurations are refused in password-free mode because they contain options that run programs (for example `up`, `down`, `plugin`, `client-connect`). Burrow tells you which option and lets you connect with the password prompt instead.
- Remove everything with the **…** menu, then **Remove VPN Access…** (asks for your password once). **Set Up VPN Access…** in the same menu runs setup later.

## Requirements banner

OpenVPN is not bundled. If it is not installed, the popover shows a banner. **Install with Homebrew** opens Terminal and runs `brew install openvpn`; if Homebrew is missing it opens brew.sh instead.

## Connecting

Click **Connect** (uses the last-used configuration) or click a configuration row.

1. After one-time setup nothing is asked here. (Without setup, macOS asks for your administrator password.)
2. If the config uses `auth-user-pass`, Burrow asks for your VPN username and password (unless saved). Tick **Remember in Keychain** to save them.
3. The status card shows each stage until it reads **Connected**, then live stats appear.

Click **Disconnect** to close the tunnel. This does not ask for the administrator password again.

## An old session is still running

If an earlier Burrow left an OpenVPN session running, Burrow asks before connecting: **Stop It and Connect**, **Connect Anyway** or **Cancel**. Stopping is recommended, because many servers ignore a second login while the first is active and the new connection would just time out.

## Credentials

- Saved logins live in the macOS Keychain (service `com.burrow.login`, one item per configuration), without a per-app allow-list, so macOS never shows an access prompt.
- Upgrading from 1.0.x: the old Keychain item (`com.burrow.vpn`) is no longer used. Enter your VPN login once more; you can delete the old item in Keychain Access.
- If the server rejects a login, the saved item is deleted and you are asked again.
- Right-click a configuration, then **Forget Saved Credentials** to remove it manually.
- Passphrases for encrypted private keys are requested when needed and are not saved.

## Configuration row menu

Right-click a row for **Forget Saved Credentials**, **Reveal in Finder** and **Remove…**. Removing deletes Burrow's copy and the saved login only.

## The log

**Log** opens the live log window. Colours: purple for Burrow's own messages, blue for connection state changes, orange for warnings, red for errors, green for "Initialization Sequence Completed". **Copy** puts the whole log on the clipboard.

## Quitting

**Quit** disconnects an active tunnel first, then exits.

## Launch flags

For scripting and testing; run the binary inside the app bundle:

```bash
Burrow.app/Contents/MacOS/Burrow --import /path/to/config.ovpn --connect "config" --disconnect-after 30
```

| Flag | Effect |
|---|---|
| `--import <file>` | Import a configuration at launch |
| `--connect <name>` | Connect the named configuration at launch |
| `--disconnect-after <s>` | Once connected, disconnect after `<s>` seconds and quit |
| `--show-popover` | Open the popover at launch and keep it open |
| `--snapshot <dir> <mode>` | Render the UI to PNGs in `<dir>` and exit. Modes: `idle`, `connecting`, `connected`, `failed`, `glyphs` |

Set `BURROW_DEBUG=1` for extra diagnostics on stderr. Log lines are always mirrored to stderr when launched from a terminal.
