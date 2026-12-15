import CryptoKit
import Foundation

/// Client for `burrow-helper`, the root-owned launcher installed once (see docs/ARCHITECTURE.md).
/// With it installed, connecting needs no password; importing or changing a configuration needs one.
enum HelperClient {
    static let installedPath = "/Library/PrivilegedHelperTools/burrow-helper"
    static let base = "/Library/Application Support/Burrow"

    static var bundled: URL? { Bundle.main.url(forResource: "burrow-helper", withExtension: nil) }

    static var bundledVersion: Int? {
        guard let url = bundled, let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") where line.hasPrefix("HELPER_VERSION=") {
            return Int(line.dropFirst("HELPER_VERSION=".count))
        }
        return nil
    }

    static var installedVersion: Int? {
        guard FileManager.default.isExecutableFile(atPath: installedPath) else { return nil }
        let r = run(installedPath, ["version"])
        return r.status == 0 ? Int(r.out.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
    }

    enum Status { case noBundle, notInstalled, outdated, ready }

    static func status() -> Status {
        guard let want = bundledVersion else { return .noBundle }
        guard let have = installedVersion else { return .notInstalled }
        return have == want ? .ready : .outdated
    }

    static var isInstalled: Bool { installedVersion != nil }

    // MARK: Process helpers (synchronous; call off the main thread)

    static func run(_ exe: String, _ args: [String]) -> (status: Int32, out: String, err: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let o = Pipe(), e = Pipe()
        p.standardOutput = o
        p.standardError = e
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, "", error.localizedDescription) }
        let od = o.fileHandleForReading.readDataToEndOfFile()
        let ed = e.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: od, as: UTF8.self), String(decoding: ed, as: UTF8.self))
    }

    /// Runs a password-free helper command through the narrow sudoers rule.
    static func sudo(_ args: [String]) -> (status: Int32, out: String, err: String) {
        run("/usr/bin/sudo", ["-n", "--", installedPath] + args)
    }

    /// Slug -> content hash of the secured configs, or nil if the sudo rule does not work.
    static func securedList() -> [String: String]? {
        let r = sudo(["list"])
        guard r.status == 0 else { return nil }
        var out: [String: String] = [:]
        for line in r.out.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            if parts.count == 2 { out[String(parts[0])] = String(parts[1]) }
        }
        return out
    }

    /// Unprivileged dry run of the helper's config validation. Returns reasons when rejected.
    static func check(_ cfg: VPNConfig) -> String? {
        let r = run(installedPath, ["check", cfg.file.path])
        return r.status == 0 ? nil : r.err.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Identity of a config

    /// Filesystem-safe, collision-resistant folder name for the protected copy.
    static func slug(_ name: String) -> String {
        var base = String(name.unicodeScalars.map { c -> Character in
            (c.isASCII && (CharacterSet.alphanumerics.contains(c) || "._-".unicodeScalars.contains(c))) ? Character(c) : "_"
        })
        base = base.replacingOccurrences(of: "..", with: "_")
        if base.isEmpty || !(base.first!.isLetter || base.first!.isNumber) { base = "c" + base }
        let hash = SHA256.hash(data: Data(name.utf8)).prefix(3).map { String(format: "%02x", $0) }.joined()
        return String(base.prefix(60)) + "-" + hash
    }

    /// Hash over every regular file in the config folder (paths and contents).
    static func contentHash(_ dir: URL) -> String {
        let fm = FileManager.default
        var files: [(String, URL)] = []
        if let en = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in en {
                if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    files.append((String(url.path.dropFirst(dir.path.count + 1)), url))
                }
            }
        }
        var h = SHA256()
        for (rel, url) in files.sorted(by: { $0.0 < $1.0 }) {
            h.update(data: Data(rel.utf8)); h.update(data: Data([0]))
            h.update(data: (try? Data(contentsOf: url)) ?? Data()); h.update(data: Data([0]))
        }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Password-free: protects the caller's own config folder (validated again by the helper).
    static func secureSelf(_ cfg: VPNConfig) -> (status: Int32, out: String, err: String) {
        sudo(["secure-self", cfg.dir.lastPathComponent, slug(cfg.name), contentHash(cfg.dir)])
    }

    // MARK: Admin-prompt commands

    static func secureCommand(_ cfg: VPNConfig) -> String {
        [installedPath, "secure", String(getuid()), slug(cfg.name), cfg.dir.path, contentHash(cfg.dir)]
            .map(Admin.quote).joined(separator: " ")
    }

    static func installCommand() -> String? {
        guard let b = bundled else { return nil }
        return [b.path, "install", NSUserName()].map(Admin.quote).joined(separator: " ")
    }

    static func uninstallCommand() -> String {
        [installedPath, "uninstall", String(getuid())].map(Admin.quote).joined(separator: " ")
    }
}
