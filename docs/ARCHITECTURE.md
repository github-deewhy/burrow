# Architecture

**Version:** 1.2.0

Burrow is a Swift Package with one executable target. `build.sh` wraps the binary into `Burrow.app`.

## Source layout

| File | Responsibility |
|---|---|
| `main.swift` | AppKit entry point |
| `AppDelegate.swift` | Status item, popover, log window, tooltip, icon animation, launch flags |
| `VPNManager.swift` | Session state machine, process launch, management-interface client |
| `ConfigStore.swift` | Config import/listing/removal, sidecar-file copying, `auth-user-pass` detection |
| `Keychain.swift` | Generic-password storage for credentials |
| `HelperClient.swift`, `Admin.swift` | Talks to the privileged helper; runs one-off admin commands via `osascript` |
| `helper/burrow-helper` | Bash helper installed as root (see below) |
| `PopoverView.swift` | SwiftUI popover UI |
| `LogView.swift`, `LogStore.swift` | Log window and rolling log buffer |
| `MenuBarIcon.swift` | Template glyphs for the menu bar |
| `Prompts.swift` | Modal credential dialog |
| `OpenVPNLocator.swift` | Finds the `openvpn` binary |
| `tools/make_icon.swift` | Generates `Resources/AppIcon.icns` |

## Starting OpenVPN

Two paths exist. With the helper installed (normal), Burrow runs `sudo -n burrow-helper start <config> <port>`, which prints a one-off management password. Without it, the legacy path below is used.

### Legacy path (no helper)

`VPNManager.connect` builds one shell command and runs it through `osascript` (`do shell script … with administrator privileges`, command passed as an argument so only shell quoting matters):

```
umask 022; openvpn --cd <config dir> --config <config> --daemon
  --writepid <pid> --log <log> --management 127.0.0.1 <port> <pwfile>
  --management-hold --management-query-passwords
```

- `--daemon` lets the admin shell return once OpenVPN has initialised; failures before that surface as `osascript` stderr.
- `--management-hold` keeps OpenVPN idle until Burrow has subscribed to events, so nothing is missed.
- `--management-query-passwords` makes OpenVPN ask for credentials over the socket instead of reading a file.
- The management port is a free localhost port chosen at launch. The socket is protected by a random password stored in a `0600` file in `~/Library/Application Support/Burrow/run/`, deleted when the session ends.

## Password-free helper

Installed once through a single admin prompt (`osascript`, `with administrator privileges`). Per-user scope: it is set up for the account that ran setup.

| What | Where |
|---|---|
| Helper script (root:wheel, 0755) | `/Library/PrivilegedHelperTools/burrow-helper` |
| `dns-updown` script (path must contain no spaces) | `/Library/PrivilegedHelperTools/burrow-dns-updown` |
| Root-owned snapshot of `openvpn` and its libraries (relinked, ad-hoc signed) | `/Library/Application Support/Burrow/openvpn/` |
| Protected config copies and run files (root, 0700) | `/Library/Application Support/Burrow/<uid>/` |
| `sudoers` rule | `/etc/sudoers.d/burrow_<uid>` |

The rule lets only that user run `start *`, `stop`, `list` and `secure-self *` of the helper as root without a password, and is checked with `visudo -cf` before it is installed.

How it limits risk:

- OpenVPN only ever runs from the root-owned snapshot, never from user-writable Homebrew folders, on root-owned copies of configs.
- `secure-self` always reads the caller's own Burrow config folder (as that user, no symlinks, at most 200 files / 8 MB) and re-validates it. Callers cannot pass arbitrary paths or OpenVPN flags.
- A denylist rejects configs with options that run programs, write files, load libraries or reconfigure the management interface (`up`, `down`, `plugin`, `client-connect`, `auth-user-pass-verify`, `management*`, `log`, `writepid`, `cd`, `setenv`, `providers`, …). File options (`ca`, `cert`, `key`, …) must stay inside the config folder. The launch line forces `--script-security 2`.
- The management password is generated per session by the helper and is root-readable only.
- `burrow-helper check <config.ovpn>` runs the validator without privileges.

Residual risk: a sudoers rule for the helper is still a privilege boundary. Anything running as you can ask the helper to start a tunnel using your protected configs. It cannot run arbitrary code as root through the helper, but you should treat the helper as part of the trusted computing base.

## Management protocol

Burrow connects with `Network.framework`, answers `ENTER PASSWORD:`, then sends `state on`, `log on all`, `bytecount 1`, `hold release`. It handles:

| Message | Effect |
|---|---|
| `>STATE:` | Drives the state machine; `CONNECTED` also yields VPN and server addresses |
| `>LOG:` / history lines | Appended to the log |
| `>BYTECOUNT:in,out` | Traffic totals; rates computed from successive samples |
| `>PASSWORD:Need 'Auth' …` | Replies from the Keychain, or prompts the user |
| `>PASSWORD:Need 'Private Key' …` | Prompts for the passphrase |
| `>PASSWORD:Verification Failed` | Deletes the saved login and re-prompts next time |

Credentials are sent with `username "Auth" "…"` / `password "Auth" "…"`, with `\` and `"` escaped.

## Disconnecting

`signal SIGTERM` over the management socket (no second admin prompt). If the socket is unreachable, or the process has not exited after 8 seconds, Burrow runs `kill <pid>` through `osascript` using the pid file.

## State machine

`disconnected → connecting(stage) → connected → disconnecting → disconnected`, with `failed(message)` reachable from `connecting`. Reconnects reported by OpenVPN move `connected → connecting("Reconnecting")`.

## UI

The UI is an `NSStatusItem` with an `NSPopover` hosting a SwiftUI view, rather than SwiftUI's `MenuBarExtra`, because tooltips, a custom animated icon and a rich popover need AppKit control. The menu-bar glyph is drawn as a template image (so macOS tints it) and animated by a 15 fps timer while connecting. The popover is sized from its hosted view's fitting size.

`@State` is avoided: with the Command Line Tools alone, the SwiftUI macro plugin it depends on is not available, so a tiny `Box<T>` observable object is used instead.

## Security notes

- Credentials never touch disk; they pass over a password-protected localhost socket.
- Keychain items are created without a per-app allow-list (macOS never prompts). They stay encrypted in the login keychain, but any program running as you can read them.
- With the helper, OpenVPN runs as root from root-owned copies; in legacy mode it runs from configs in a user-writable folder (see the README's known limitations).
- The app is ad-hoc signed with a fixed designated requirement (`identifier "com.burrow.app"`) so its identity survives rebuilds.
