import Foundation

struct VPNConfig: Identifiable, Hashable {
    let name: String
    let dir: URL
    let needsAuth: Bool
    var id: String { name }
    var file: URL { dir.appendingPathComponent("config.ovpn") }
}

/// Configs live in ~/Library/Application Support/Burrow/configs/<name>/config.ovpn,
/// together with any files the config references (ca, cert, key, tls-auth, ...).
final class ConfigStore: ObservableObject {
    @Published private(set) var configs: [VPNConfig] = []
    /// Config names that have a login saved in the Keychain (cached; refreshed on reload).
    @Published private(set) var savedLogins: Set<String> = []

    static let appSupport: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Burrow", isDirectory: true)
    }()
    static let configsDir = appSupport.appendingPathComponent("configs", isDirectory: true)

    /// Directives whose first argument is a file path.
    private static let fileDirectives: Set<String> = [
        "ca", "cert", "key", "dh", "pkcs12", "tls-auth", "tls-crypt", "tls-crypt-v2",
        "crl-verify", "extra-certs", "secret", "askpass", "auth-user-pass", "http-proxy-user-pass",
    ]

    init() {
        try? FileManager.default.createDirectory(at: Self.configsDir, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: Self.configsDir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        configs = dirs.compactMap { dir -> VPNConfig? in
            let file = dir.appendingPathComponent("config.ovpn")
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            return VPNConfig(name: dir.lastPathComponent, dir: dir, needsAuth: Self.needsAuth(text))
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        refreshLogins()
    }

    func refreshLogins() {
        savedLogins = Set(configs.filter { Keychain.exists(account: $0.name) }.map(\.name))
    }

    func forgetLogin(_ cfg: VPNConfig) {
        Keychain.delete(account: cfg.name)
        refreshLogins()
    }

    /// `auth-user-pass` with no file argument means "ask the management interface".
    static func needsAuth(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { line in
            let t = tokenize(String(line))
            return t.first == "auth-user-pass" && t.count == 1
        }
    }

    /// Whitespace tokenizer honouring "double" and 'single' quotes; stops at comments.
    static func tokenize(_ line: String) -> [String] {
        var tokens: [String] = []
        var cur = ""
        var quote: Character?
        var inToken = false
        for ch in line {
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch; inToken = true
            } else if ch == " " || ch == "\t" || ch == "\r" {
                if inToken { tokens.append(cur); cur = ""; inToken = false }
            } else if (ch == "#" || ch == ";") && !inToken {
                break
            } else {
                cur.append(ch); inToken = true
            }
        }
        if inToken { tokens.append(cur) }
        return tokens
    }

    /// Imports a .ovpn plus the files it references. Returns the config and any warnings.
    func importConfig(from source: URL) throws -> (VPNConfig, [String]) {
        let fm = FileManager.default
        let text = try String(contentsOf: source, encoding: .utf8)
        let srcDir = source.deletingLastPathComponent()

        var name = source.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if name.isEmpty || name.hasPrefix(".") { name = "config" }
        var dest = Self.configsDir.appendingPathComponent(name, isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: dest.path) {
            dest = Self.configsDir.appendingPathComponent("\(name) \(n)", isDirectory: true)
            n += 1
        }
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)

        var warnings: [String] = []
        var out: [String] = []
        var inlineTag: String?

        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if let tag = inlineTag {
                out.append(rawLine)
                if trimmed == "</\(tag)>" { inlineTag = nil }
                continue
            }
            if trimmed.hasPrefix("<"), trimmed.hasSuffix(">"), !trimmed.hasPrefix("</") {
                inlineTag = String(trimmed.dropFirst().dropLast())
                out.append(rawLine)
                continue
            }
            let tokens = Self.tokenize(rawLine)
            guard let directive = tokens.first, Self.fileDirectives.contains(directive), tokens.count >= 2 else {
                out.append(rawLine)
                continue
            }
            let arg = tokens[1]
            if arg == "stdin" || arg == "[[INLINE]]" { out.append(rawLine); continue }

            let isAbsolute = arg.hasPrefix("/") || arg.hasPrefix("~")
            let srcFile = isAbsolute
                ? URL(fileURLWithPath: (arg as NSString).expandingTildeInPath)
                : srcDir.appendingPathComponent(arg)
            guard fm.fileExists(atPath: srcFile.path) else {
                warnings.append("Referenced file not found: \(arg)")
                out.append(rawLine)
                continue
            }
            // Keep relative paths relative (unless they escape the folder); flatten absolute ones.
            let rel: String = (!isAbsolute && !arg.contains("..")) ? arg : srcFile.lastPathComponent
            let target = dest.appendingPathComponent(rel)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fm.fileExists(atPath: target.path) { try fm.copyItem(at: srcFile, to: target) }
            let rest = tokens.dropFirst(2).map { Self.quoteArg($0) }
            out.append(([directive, Self.quoteArg(rel)] + rest).joined(separator: " "))
        }

        try out.joined(separator: "\n").write(to: dest.appendingPathComponent("config.ovpn"),
                                              atomically: true, encoding: .utf8)
        reload()
        guard let cfg = configs.first(where: { $0.dir == dest }) ?? configs.first(where: { $0.name == dest.lastPathComponent }) else {
            throw CocoaError(.fileReadUnknown)
        }
        return (cfg, warnings)
    }

    func remove(_ cfg: VPNConfig) {
        try? FileManager.default.removeItem(at: cfg.dir)
        Keychain.delete(account: cfg.name)
        reload()
    }

    private static func quoteArg(_ s: String) -> String {
        s.contains(where: { $0 == " " || $0 == "\t" }) ? "\"\(s)\"" : s
    }
}
