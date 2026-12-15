import AppKit
import Foundation

enum OpenVPNLocator {
    static let candidates = [
        "/opt/homebrew/sbin/openvpn",
        "/opt/homebrew/bin/openvpn",
        "/usr/local/sbin/openvpn",
        "/usr/local/bin/openvpn",
    ]

    static let brewCandidates = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]

    static func brew() -> String? {
        brewCandidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Opens Terminal running `brew install openvpn` so the user can watch (and answer prompts).
    /// Falls back to the Homebrew website when Homebrew itself is missing.
    static func installWithHomebrew() {
        guard let brew = brew() else {
            NSWorkspace.shared.open(URL(string: "https://brew.sh")!)
            return
        }
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("burrow-install-openvpn.command")
        let text = "#!/bin/zsh\n\"\(brew)\" install openvpn\necho\necho 'Done. You can close this window and return to Burrow.'\n"
        try? text.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        NSWorkspace.shared.open(script)
    }

    static func find() -> String? {
        if ProcessInfo.processInfo.environment["BURROW_NO_OPENVPN"] != nil { return nil }   // for testing the banner
        let fm = FileManager.default
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }
}
