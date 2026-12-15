import AppKit
import Foundation
import Network

/// Drives one OpenVPN session: launches openvpn as root (via an osascript admin prompt),
/// then talks to its localhost management interface for state, log, credentials and shutdown.
/// All members are used on the main thread.
final class VPNManager: ObservableObject {
    enum State: Equatable {
        case disconnected
        case connecting(String)
        case connected
        case disconnecting
        case failed(String)
    }

    struct ConnectionInfo: Equatable {
        var since: Date?
        var localIP: String?
        var serverIP: String?
        var bytesIn: UInt64 = 0
        var bytesOut: UInt64 = 0
        var rateIn: Double = 0   // bytes per second
        var rateOut: Double = 0
    }

    @Published private(set) var state: State = .disconnected
    @Published private(set) var info = ConnectionInfo()
    private var lastSample: (time: Date, bytesIn: UInt64, bytesOut: UInt64)?
    @Published private(set) var active: VPNConfig?
    let log: LogStore

    // Session plumbing
    private var conn: NWConnection?
    private var gen = 0
    private var rx = Data()
    private var sentMgmtPassword = false
    private var port: UInt16 = 0
    private var mgmtPassword = ""
    private var authFailed = false
    private var promptActive = false
    private var quitWhenDone = false
    private var killTimer: DispatchWorkItem?

    private let runDir = ConfigStore.appSupport.appendingPathComponent("run", isDirectory: true)
    private var pidFile: URL { runDir.appendingPathComponent("openvpn.pid") }
    private var logFile: URL { runDir.appendingPathComponent("openvpn.log") }
    private var pwFile: URL { runDir.appendingPathComponent("mgmt.pw") }

    init(log: LogStore) { self.log = log }

    var isIdle: Bool {
        switch state {
        case .disconnected, .failed: return true
        default: return false
        }
    }

    var statusText: String {
        switch state {
        case .disconnected: return "Disconnected"
        case .connecting(let s): return "Connecting… (\(s))"
        case .connected: return "Connected" + (active.map { " to \($0.name)" } ?? "")
        case .disconnecting: return "Disconnecting…"
        case .failed(let m): return "Error: \(m)"
        }
    }

    /// Forces a state for UI snapshots (`--snapshot`); not used in normal operation.
    func demo(_ s: State, config: VPNConfig?, info: ConnectionInfo = ConnectionInfo()) {
        active = config
        self.info = info
        state = s
    }

    // MARK: - Connect

    /// How a session will be launched.
    private enum Plan { case legacy, needsInstall, needsSecure, ready }

    private var usingHelper = false
    private var currentLogPath: URL { usingHelper
        ? URL(fileURLWithPath: HelperClient.base + "/\(getuid())/openvpn.log") : logFile }
    @Published private(set) var helperInstalled = false
    @Published private(set) var openVPNPresent = OpenVPNLocator.find() != nil
    @Published private(set) var brewPresent = OpenVPNLocator.brew() != nil

    /// Re-checks OpenVPN, Homebrew and the helper (cheap; called whenever the popover opens).
    func refreshEnvironment() {
        openVPNPresent = OpenVPNLocator.find() != nil
        brewPresent = OpenVPNLocator.brew() != nil
        DispatchQueue.global().async {
            let ok = HelperClient.isInstalled
            DispatchQueue.main.async { if self.helperInstalled != ok { self.helperInstalled = ok } }
        }
    }

    func connect(_ cfg: VPNConfig) {
        guard isIdle else { return }
        guard OpenVPNLocator.find() != nil else {
            fail("OpenVPN is not installed — see the banner in the Burrow menu")
            return
        }
        active = cfg
        authFailed = false
        sentMgmtPassword = false
        rx.removeAll()
        setState(.connecting("Preparing"))
        log.add("[burrow] Connecting \(cfg.name)")

        DispatchQueue.global(qos: .userInitiated).async {
            let stale = Self.staleSessions()
            if !stale.isEmpty {
                DispatchQueue.main.async { self.resolveStale(stale, for: cfg) }
                return
            }
            self.planAndProceed(cfg)
        }
    }

    // MARK: Sessions left over from an earlier Burrow

    struct StaleSession { let pid: Int; let helperOwned: Bool }

    /// OpenVPN processes started from Burrow's config folders that this instance does not manage
    /// (for example after Burrow crashed or was force-quit). They can block a new connection: many
    /// servers silently ignore a second login while the first one is still active.
    static func staleSessions() -> [StaleSession] {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,command="]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        var found: [StaleSession] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard let sp = t.firstIndex(of: " "), let pid = Int(t[..<sp]) else { continue }
            let cmd = String(t[sp...])
            guard cmd.contains("openvpn"), cmd.contains("--config"), pid != Int(ProcessInfo.processInfo.processIdentifier) else { continue }
            let helper = cmd.contains("--cd /Library/Application Support/Burrow/")
            let legacy = cmd.contains("/Application Support/Burrow/configs/") && !helper
            if helper || legacy { found.append(StaleSession(pid: pid, helperOwned: helper)) }
        }
        return found
    }

    private func resolveStale(_ stale: [StaleSession], for cfg: VPNConfig) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "A VPN session is already running"
        a.informativeText = "An earlier OpenVPN session started by Burrow is still active (process \(stale.map { String($0.pid) }.joined(separator: ", "))). Many VPN servers ignore a second connection while the first is open, so “\(cfg.name)” would time out.\n\nStop the old session and connect?"
        a.addButton(withTitle: "Stop It and Connect")
        a.addButton(withTitle: "Connect Anyway")
        a.addButton(withTitle: "Cancel")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            setState(.connecting("Stopping old session"))
            stopStale(stale) { [weak self] ok in
                guard let self else { return }
                if ok { self.log.add("[burrow] Old session stopped"); self.afterStaleCheck(cfg) }
                else { self.fail("Couldn't stop the old session") }
            }
        case .alertSecondButtonReturn:
            afterStaleCheck(cfg)
        default:
            active = nil; setState(.disconnected)
        }
    }

    private func afterStaleCheck(_ cfg: VPNConfig) {
        DispatchQueue.global(qos: .userInitiated).async { self.planAndProceed(cfg) }
    }

    private func stopStale(_ stale: [StaleSession], done: @escaping (Bool) -> Void) {
        let helperOnes = stale.filter(\.helperOwned), legacyOnes = stale.filter { !$0.helperOwned }
        DispatchQueue.global(qos: .userInitiated).async {
            if !helperOnes.isEmpty { _ = HelperClient.sudo(["stop"]) }
            let finish = {
                for _ in 0..<20 where !Self.staleSessions().isEmpty { Thread.sleep(forTimeInterval: 0.25) }
                let left = Self.staleSessions().isEmpty
                DispatchQueue.main.async { done(left) }
            }
            if legacyOnes.isEmpty { finish(); return }
            // Sessions started before helper setup run as root and need one administrator approval to stop.
            Admin.run(legacyOnes.map { "kill \($0.pid)" }.joined(separator: "; "),
                      prompt: "Burrow needs your password once to stop the old VPN session.") { _, _ in
                DispatchQueue.global().async(execute: finish)
            }
        }
    }

    private func planAndProceed(_ cfg: VPNConfig) {
        do {
            var plan: Plan = .legacy
            if HelperClient.bundled != nil, !self.setupDeclinedThisSession {
                if HelperClient.status() != .ready { plan = .needsInstall }
                else if let list = HelperClient.securedList() {
                    plan = list[HelperClient.slug(cfg.name)] == HelperClient.contentHash(cfg.dir) ? .ready : .needsSecure
                } else { plan = .needsInstall }   // sudo rule missing or broken
            }
            DispatchQueue.main.async { self.proceed(cfg, plan) }
        }
    }

    private func proceed(_ cfg: VPNConfig, _ plan: Plan) {
        guard case .connecting = state else { return }
        switch plan {
        case .legacy: startLegacy(cfg)
        case .needsInstall: offerHelperInstall(cfg)
        case .needsSecure: secureThenStart(cfg)
        case .ready: startViaHelper(cfg)
        }
    }

    // MARK: Helper mode (no password per connect)

    private var setupDeclinedThisSession = false

    /// One plain-language question, asked once. Returns true if the user agreed.
    private func askForSetup() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "One-time setup"
        a.informativeText = "Burrow needs your permission once so it can start and stop VPN connections for you.\n\nYou'll enter your Mac password one time. After that, connecting and disconnecting never ask again."
        a.addButton(withTitle: "Continue")
        a.addButton(withTitle: "Not Now")
        return a.runModal() == .alertFirstButtonReturn
    }

    private func offerHelperInstall(_ cfg: VPNConfig) {
        if setupDeclinedThisSession { startLegacy(cfg); return }
        if askForSetup() {
            installHelper(thenConnect: cfg)
        } else {
            setupDeclinedThisSession = true      // use the password prompt for this session, don't nag
            startLegacy(cfg)
        }
    }

    /// First launch: offer the setup before the user's first connection.
    func offerSetupAtLaunch(configs: [VPNConfig]) {
        guard isIdle, OpenVPNLocator.find() != nil, !setupDeclinedThisSession, HelperClient.bundled != nil else { return }
        DispatchQueue.global().async {
            let needs = HelperClient.status() != .ready
            DispatchQueue.main.async {
                guard needs, self.isIdle else { return }
                if self.askForSetup() { self.installHelper(securing: configs) }
                else { self.setupDeclinedThisSession = true }
            }
        }
    }

    /// Installs the helper and protects the given configs in one admin prompt.
    func installHelper(thenConnect cfg: VPNConfig? = nil, securing configs: [VPNConfig] = []) {
        guard let install = HelperClient.installCommand() else { fail("helper not found in the app bundle"); return }
        let all = ([cfg].compactMap { $0 } + configs)
        let unique = Dictionary(grouping: all, by: \.name).compactMap { $0.value.first }
        let command = ([install] + unique.map { HelperClient.secureCommand($0) })
            .joined(separator: " && ")
        if cfg == nil { /* standalone setup from the menu */ } else { setState(.connecting("Waiting for administrator approval")) }
        log.add("[burrow] Installing helper…")
        Admin.run(command, prompt: "Burrow needs your password once to set up VPN connections. You won't be asked again.") { [weak self] status, err in
            guard let self else { return }
            if status != 0 {
                if Admin.isCancel(err) {
                    self.log.add("[burrow] Helper installation cancelled")
                    if cfg != nil { self.active = nil; self.setState(.disconnected) }
                } else {
                    self.log.add("[burrow] Helper installation failed: \(err.trimmingCharacters(in: .whitespacesAndNewlines))")
                    if cfg != nil { self.fail("helper installation failed") }
                }
                return
            }
            self.log.add("[burrow] Helper installed")
            self.helperInstalled = true
            if let cfg { self.startViaHelper(cfg) }
        }
    }

    func uninstallHelper() {
        log.add("[burrow] Removing helper…")
        Admin.run(HelperClient.uninstallCommand(), prompt: "Burrow needs your password to remove VPN access.") { [weak self] status, err in
            guard let self else { return }
            if status == 0 { self.log.add("[burrow] Helper removed"); self.helperInstalled = false }
            else if !Admin.isCancel(err) { self.log.add("[burrow] Helper removal failed: \(err)") }
        }
    }

    /// Protects a new or changed configuration with no password prompt.
    private func secureThenStart(_ cfg: VPNConfig) {
        setState(.connecting("Preparing configuration"))
        DispatchQueue.global(qos: .userInitiated).async {
            let r = HelperClient.secureSelf(cfg)
            DispatchQueue.main.async {
                guard case .connecting = self.state else { return }
                if r.status == 0 { self.startViaHelper(cfg); return }
                let problem = r.err.replacingOccurrences(of: "burrow-helper: ", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self.log.add("[burrow] \(problem)")
                if r.err.contains("password is required") || r.err.contains("not allowed") { self.offerHelperInstall(cfg); return }
                NSApp.activate(ignoringOtherApps: true)
                let a = NSAlert()
                a.messageText = "“\(cfg.name)” can't use password-free connect"
                a.informativeText = "For safety, Burrow only runs configurations without options that execute programs:\n\n\(problem)\n\nYou can still connect with the password prompt."
                a.addButton(withTitle: "Connect With Password")
                a.addButton(withTitle: "Cancel")
                if a.runModal() == .alertFirstButtonReturn { self.startLegacy(cfg) }
                else { self.active = nil; self.setState(.disconnected) }
            }
        }
    }

    private func startViaHelper(_ cfg: VPNConfig) {
        usingHelper = true
        setState(.connecting("Starting tunnel"))
        port = Self.freePort()
        let slug = HelperClient.slug(cfg.name)
        let p = port
        DispatchQueue.global(qos: .userInitiated).async {
            let r = HelperClient.sudo(["start", slug, String(p)])
            DispatchQueue.main.async {
                guard case .connecting = self.state else { return }
                if r.status != 0 {
                    let err = r.err.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.log.add("[burrow] helper: \(err)")
                    if err.contains("password is required") || err.contains("not allowed") {
                        self.offerHelperInstall(cfg)      // rule vanished: offer to reinstall
                    } else {
                        self.fail("helper could not start the tunnel")
                    }
                    return
                }
                self.mgmtPassword = r.out.split(separator: "\n").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                self.openManagement(attempt: 0)
            }
        }
    }

    // MARK: Legacy mode (admin password on every connect)

    private func startLegacy(_ cfg: VPNConfig) {
        guard let bin = OpenVPNLocator.find() else { fail("openvpn not found"); return }
        usingHelper = false
        setState(.connecting("Waiting for administrator approval"))
        log.add("[burrow] Using \(bin) with the administrator password prompt")
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: runDir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            for f in [pidFile, logFile, pwFile] { try? fm.removeItem(at: f) }
            mgmtPassword = Self.randomToken()
            fm.createFile(atPath: logFile.path, contents: nil, attributes: [.posixPermissions: 0o644])
            fm.createFile(atPath: pwFile.path, contents: Data(mgmtPassword.utf8),
                          attributes: [.posixPermissions: 0o600])
        } catch {
            fail("cannot prepare run directory: \(error.localizedDescription)")
            return
        }
        port = Self.freePort()

        let args = [
            bin,
            "--cd", cfg.dir.path,
            "--config", cfg.file.path,
            "--daemon",
            "--writepid", pidFile.path,
            "--log", logFile.path,
            "--management", "127.0.0.1", String(port), pwFile.path,
            "--management-hold",
            "--management-query-passwords",
        ]
        let command = "umask 022; " + args.map(Self.shellQuote).joined(separator: " ")

        Admin.run(command, prompt: "Burrow needs administrator access to start OpenVPN.") { [weak self] status, err in
            guard let self else { return }
            if status != 0 {
                if Admin.isCancel(err) {
                    self.log.add("[burrow] Admin authorization cancelled")
                    self.active = nil
                    self.setState(.disconnected)
                } else {
                    let msg = err.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.log.add("[burrow] openvpn failed to start: \(msg)")
                    self.fail("openvpn failed to start")
                }
                return
            }
            self.setState(.connecting("Starting tunnel"))
            self.openManagement(attempt: 0)
        }
    }

    // MARK: - Disconnect

    func disconnect() {
        switch state {
        case .connecting, .connected:
            setState(.disconnecting)
            log.add("[burrow] Disconnecting")
            if conn != nil && sentMgmtPassword {
                send("signal SIGTERM")
            } else {
                killViaAdmin()
                return
            }
            killTimer?.cancel()
            let t = DispatchWorkItem { [weak self] in
                guard let self, self.state == .disconnecting else { return }
                self.log.add("[burrow] Graceful stop timed out; killing process")
                self.killViaAdmin()
            }
            killTimer = t
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: t)
        default:
            break
        }
    }

    /// Disconnects (if needed), then terminates the app.
    func quit() {
        if isIdle { NSApp.terminate(nil); return }
        quitWhenDone = true
        disconnect()
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { NSApp.terminate(nil) }
    }

    /// Fallback when management is unreachable: stop the root openvpn (helper `stop`, or admin `kill` via the pid file).
    private func killViaAdmin() { forceKill { [weak self] in self?.finishSession(.disconnected) } }

    private func forceKill(then done: @escaping () -> Void) {
        if usingHelper {
            DispatchQueue.global().async {
                _ = HelperClient.sudo(["stop"])
                DispatchQueue.main.async(execute: done)
            }
            return
        }
        guard let pidStr = try? String(contentsOf: pidFile, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines), let pid = Int(pidStr) else {
            done(); return
        }
        Admin.run("kill \(pid)", prompt: "Burrow needs administrator access to stop OpenVPN.") { _, _ in done() }
    }

    // MARK: - Management connection

    private func openManagement(attempt: Int) {
        gen += 1
        let myGen = gen
        let c = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        conn = c
        c.stateUpdateHandler = { [weak self] st in
            guard let self, myGen == self.gen else { return }
            switch st {
            case .ready:
                self.receive(c, gen: myGen)
            case .failed, .waiting:
                c.cancel()
                self.gen += 1
                if self.state == .disconnecting || self.isIdle { return }
                if attempt < 40 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        if case .connecting = self.state { self.openManagement(attempt: attempt + 1) }
                    }
                } else {
                    self.log.add("[burrow] Could not reach the management interface")
                    self.killViaAdminThenFail("management interface unreachable")
                }
            default:
                break
            }
        }
        c.start(queue: .main)
    }

    private func killViaAdminThenFail(_ msg: String) { forceKill { [weak self] in self?.fail(msg) } }

    private func receive(_ c: NWConnection, gen myGen: Int) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, complete, error in
            guard let self, myGen == self.gen else { return }
            if let d = data, !d.isEmpty {
                self.rx.append(d)
                self.drain()
            }
            if complete || error != nil {
                self.socketClosed()
                return
            }
            self.receive(c, gen: myGen)
        }
    }

    private func drain() {
        while let nl = rx.firstIndex(of: 0x0A) {
            let lineData = rx[rx.startIndex..<nl]
            rx.removeSubrange(rx.startIndex...nl)
            let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .newlines)
            handle(line)
        }
        // The password prompt has no trailing newline.
        if !sentMgmtPassword, String(decoding: rx, as: UTF8.self).hasPrefix("ENTER PASSWORD") {
            rx.removeAll()
            sentMgmtPassword = true
            send(mgmtPassword)
        }
    }

    private func send(_ s: String) {
        guard let c = conn else { return }
        c.send(content: Data((s + "\n").utf8), completion: .contentProcessed { _ in })
    }

    private func handle(_ line: String) {
        if line.isEmpty { return }
        if line.hasPrefix(">LOG:") {
            appendLogLine(String(line.dropFirst(5)))
        } else if line.hasPrefix(">STATE:") {
            handleState(String(line.dropFirst(7)))
        } else if line.hasPrefix(">BYTECOUNT:") {
            handleBytes(String(line.dropFirst(11)))
        } else if line.hasPrefix(">PASSWORD:") {
            handlePassword(String(line.dropFirst(10)))
        } else if line.hasPrefix("SUCCESS: password is correct") {
            // Authenticated to management: subscribe, then release the startup hold.
            send("state on")
            send("log on all")
            send("bytecount 1")
            send("hold release")
        } else if line.hasPrefix(">INFO:") || line.hasPrefix("ERROR") {
            log.add("[mgmt] \(line)")
        } else if let r = line.range(of: #"^\d{9,},[A-Za-z]*,"#, options: .regularExpression) {
            // History line from `log on all`: "<epoch>,<flags>,<message>"
            appendLogLine(line, historyPrefix: r)
        }
        // SUCCESS:/END/>HOLD: lines are ignored.
    }

    private func appendLogLine(_ s: String, historyPrefix: Range<String.Index>? = nil) {
        let parts = s.split(separator: ",", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else { log.add(s); return }
        let date = TimeInterval(parts[0]).map { Date(timeIntervalSince1970: $0) } ?? Date()
        log.add(String(parts[2]), at: date)
    }

    private func handleState(_ s: String) {
        // "<epoch>,<NAME>,<desc>,<local ip>,<remote ip>,..."
        let p = s.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard p.count >= 2 else { return }
        let name = p[1]
        let desc = p.count > 2 ? p[2] : ""
        log.add("[state] \(name) \(desc)", at: TimeInterval(p[0]).map { Date(timeIntervalSince1970: $0) } ?? Date())
        switch name {
        case "CONNECTED":
            if case .disconnecting = state { return }
            func field(_ i: Int) -> String? { p.count > i && !p[i].isEmpty ? p[i] : nil }
            lastSample = nil
            info = ConnectionInfo(since: Date(), localIP: field(3), serverIP: field(4))
            setState(.connected)
        case "EXITING":
            if state != .disconnecting { setState(.disconnecting) }
        default:
            switch state {
            case .connecting, .connected: setState(.connecting(Self.stageLabel(name)))
            default: break
            }
        }
    }

    private func handleBytes(_ s: String) {
        let v = s.split(separator: ",").compactMap { UInt64($0) }
        guard v.count == 2 else { return }
        let now = Date()
        if let last = lastSample, v[0] >= last.bytesIn, v[1] >= last.bytesOut {
            let dt = now.timeIntervalSince(last.time)
            if dt > 0 {
                info.rateIn = Double(v[0] - last.bytesIn) / dt
                info.rateOut = Double(v[1] - last.bytesOut) / dt
            }
        }
        lastSample = (now, v[0], v[1])
        info.bytesIn = v[0]
        info.bytesOut = v[1]
    }

    static func stageLabel(_ name: String) -> String {
        switch name {
        case "RESOLVE": return "Resolving server"
        case "TCP_CONNECT": return "Opening connection"
        case "WAIT": return "Contacting server"
        case "AUTH": return "Authenticating"
        case "GET_CONFIG": return "Receiving configuration"
        case "ASSIGN_IP": return "Assigning address"
        case "ADD_ROUTES": return "Adding routes"
        case "RECONNECTING": return "Reconnecting"
        default: return name.capitalized
        }
    }

    private func handlePassword(_ s: String) {
        guard let cfg = active else { return }
        if s.hasPrefix("Verification Failed") {
            authFailed = true
            Keychain.delete(account: cfg.name)
            log.add("[burrow] Authentication failed; saved credentials removed")
        } else if s.contains("Need 'Auth' username/password") {
            if !authFailed, let saved = Keychain.load(account: cfg.name) {
                sendAuth(saved.username, saved.password)
                return
            }
            promptForAuth(cfg)
        } else if s.contains("Need 'Private Key' password") {
            promptForKey(cfg)
        } else {
            log.add("[burrow] Unsupported password request: \(s)")
        }
    }

    private func promptForAuth(_ cfg: VPNConfig) {
        guard !promptActive else { return }
        promptActive = true
        DispatchQueue.main.async {
            let ans = askCredentials(title: "VPN login for “\(cfg.name)”",
                                     message: self.authFailed ? "The server rejected the credentials. Try again." : "Enter your VPN username and password.",
                                     askUsername: true)
            self.promptActive = false
            guard let ans else { self.disconnect(); return }
            if ans.remember {
                Keychain.save(.init(username: ans.username, password: ans.password), account: cfg.name)
            }
            self.authFailed = false
            self.sendAuth(ans.username, ans.password)
        }
    }

    private func promptForKey(_ cfg: VPNConfig) {
        guard !promptActive else { return }
        promptActive = true
        DispatchQueue.main.async {
            let ans = askCredentials(title: "Private key passphrase",
                                     message: "“\(cfg.name)” needs the passphrase for its private key.",
                                     askUsername: false)
            self.promptActive = false
            guard let ans else { self.disconnect(); return }
            self.send("password \"Private Key\" \"\(Self.mgmtEscape(ans.password))\"")
        }
    }

    private func sendAuth(_ user: String, _ pass: String) {
        send("username \"Auth\" \"\(Self.mgmtEscape(user))\"")
        send("password \"Auth\" \"\(Self.mgmtEscape(pass))\"")
    }

    private func socketClosed() {
        gen += 1
        conn?.cancel()
        conn = nil
        switch state {
        case .connected, .disconnecting:
            finishSession(.disconnected)
        case .connecting:
            let tail = Self.tail(of: currentLogPath, lines: 6)
            if !tail.isEmpty { log.add("[openvpn.log]\n" + tail) }
            finishSession(.failed(authFailed ? "authentication failed" : "openvpn exited before connecting"))
        default:
            break
        }
    }

    // MARK: - State helpers

    private func fail(_ msg: String) {
        log.add("[burrow] Error: \(msg)")
        finishSession(.failed(msg))
    }

    private func finishSession(_ final: State) {
        killTimer?.cancel()
        gen += 1
        conn?.cancel()
        conn = nil
        try? FileManager.default.removeItem(at: pwFile)
        try? FileManager.default.removeItem(at: pidFile)
        sentMgmtPassword = false
        info = ConnectionInfo()
        lastSample = nil
        if case .failed = final {} else { active = nil }
        setState(final)
        if quitWhenDone { NSApp.terminate(nil) }
    }

    private func setState(_ s: State) {
        guard state != s else { return }
        state = s
    }

    // MARK: - Utilities

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func mgmtEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func freePort() -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var a = addr
        _ = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        return UInt16(bigEndian: a.sin_port)
    }

    static func tail(of url: URL, lines: Int) -> String {
        guard let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s.split(separator: "\n").suffix(lines).joined(separator: "\n")
    }
}
