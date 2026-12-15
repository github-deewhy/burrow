# Troubleshooting

**Version:** 1.2.0

Always start with **Log** in the popover. Copying the log is the best thing to attach to a bug report; remove usernames and addresses first.

## "openvpn not found"

Install OpenVPN (`brew install openvpn`), or use **Install with Homebrew** in the popover banner. Burrow searches `/opt/homebrew/sbin`, `/opt/homebrew/bin`, `/usr/local/sbin` and `/usr/local/bin`.

## Nothing happens after clicking Connect

If you have not completed one-time setup, macOS shows an administrator password prompt, which can be behind other windows. If you cancel it, the state returns to "Not connected". After setup no prompt appears; if one does, set up again from the **…** menu.

## "openvpn failed to start"

The message from `osascript` or the tail of the OpenVPN log appears in the log window. Typical causes are configuration errors (unknown or removed options after upgrading OpenVPN), missing referenced files (check the import warnings) and an unavailable tun device.

## Older configs (Synology, DD-WRT, …)

Modern OpenVPN (2.6/2.7) deprecates options common in old configs: `comp-lzo` (compression), `cipher` without a matching `data-ciphers`, legacy `tls-cipher` suites. These usually produce warnings, not failures. On macOS the device must be `tun` or `utunN`; names such as `tun2001` can fail to open.

## "TLS key negotiation failed to occur within 60 seconds"

The server did not answer. Besides network problems, the usual cause is another session still using the same login. Burrow now detects sessions left by an earlier Burrow and offers to stop them. A session started outside Burrow (for example by Tunnelblick or the command line) is not detected: stop it first.

## Authentication failed

Burrow deletes the saved login and asks again on the next attempt. Check the username and password and any server-side lockout.

## An openvpn process is still running

If Burrow crashes or is force-quit while connected, OpenVPN keeps running and a new Burrow instance cannot manage it. Quit it manually:

```bash
pgrep -fl openvpn          # find the process
sudo kill <pid>            # stop it
```

## "Can't use password-free connect"

The configuration contains an option that could run programs as root (the message names it). Remove the option, or choose **Connect With Password**.

## Setup failed

The log shows the helper's message. Setup needs an administrator account, `/etc/sudoers` including `/etc/sudoers.d`, and OpenVPN installed. Remove and redo it from the **…** menu.

## Keychain asks for access

Versions before 1.1.0 stored logins tied to one build of the app, so macOS asked again after rebuilds. From 1.1.0 logins use a new item (`com.burrow.login`) with no per-app prompt. If you still see a prompt for `com.burrow.vpn`, it is the old item: delete it in Keychain Access and enter your login again in Burrow.

## Tooltip or popover looks stale

Reopen the popover; it reloads the configuration list each time. The tooltip updates about once a second while connected.

## Reporting a bug

Include the Burrow version (popover footer), macOS version, OpenVPN version (`openvpn --version`) and the sanitised log.
