import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let logs = LogStore()
    let store = ConfigStore()
    lazy var vpn = VPNManager(log: logs)

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var logWindow: NSWindow?
    private var bag = Set<AnyCancellable>()
    private var animTimer: Timer?
    private var animPhase = 0.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            b.image = MenuBarIcon.image(.idle)
            b.target = self
            b.action = #selector(togglePopover(_:))
            b.toolTip = tooltip()
        }

        let actions = PopoverActions(
            connect: { [weak self] cfg in self?.popover.performClose(nil); self?.vpn.connect(cfg) },
            disconnect: { [weak self] in self?.vpn.disconnect() },
            importConfig: { [weak self] in self?.importConfig() },
            showLog: { [weak self] in self?.showLog() },
            reveal: { cfg in NSWorkspace.shared.activateFileViewerSelecting([cfg.file]) },
            forget: { [weak self] cfg in self?.store.forgetLogin(cfg) },
            remove: { [weak self] cfg in self?.remove(cfg) },
            quit: { [weak self] in self?.vpn.quit() },
            installOpenVPN: { OpenVPNLocator.installWithHomebrew() },
            recheck: { [weak self] in self?.vpn.refreshEnvironment() },
            setupHelper: { [weak self] in
                guard let self else { return }
                self.popover.performClose(nil)
                self.vpn.installHelper(securing: self.store.configs)
            },
            removeHelper: { [weak self] in self?.popover.performClose(nil); self?.vpn.uninstallHelper() }
        )
        let host = NSHostingController(rootView: PopoverView(vpn: vpn, store: store, actions: actions))
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true

        vpn.$state.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.refreshIcon(); self?.refreshTooltip()
            DispatchQueue.main.async { self?.resizePopover() }
        }.store(in: &bag)
        store.$configs.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.resizePopover() }.store(in: &bag)
        vpn.$openVPNPresent.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.resizePopover() }
        }.store(in: &bag)
        vpn.$info.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshTooltip() }.store(in: &bag)

        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 2 < CommandLine.arguments.count {
            snapshot(dir: CommandLine.arguments[i + 1], mode: CommandLine.arguments[i + 2], actions: actions)
            return
        }
        handleLaunchFlags()
        if CommandLine.arguments.count == 1 {   // normal launch (no scripting flags): offer one-time setup
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self else { return }
                self.vpn.offerSetupAtLaunch(configs: self.store.configs)
            }
        }
    }

    /// Renders the popover/log UI to PNGs in `dir` for the given demo mode, then quits.
    private func snapshot(dir: String, mode: String, actions: PopoverActions) {
        let cfg = store.configs.first
        let info = VPNManager.ConnectionInfo(since: Date().addingTimeInterval(-754), localIP: "10.9.0.2",
                                             serverIP: "203.0.113.7", bytesIn: 48_300_000, bytesOut: 5_100_000,
                                             rateIn: 1_240_000, rateOut: 86_000)
        switch mode {
        case "connected": vpn.demo(.connected, config: cfg, info: info)
        case "connecting": vpn.demo(.connecting("Authenticating"), config: cfg)
        case "failed": vpn.demo(.failed("authentication failed"), config: cfg)
        default: break
        }
        logs.add("[burrow] Connecting \(cfg?.name ?? "test") using /opt/homebrew/sbin/openvpn")
        logs.add("[state] RESOLVE ")
        logs.add("TLS: Initial packet from [AF_INET]203.0.113.7:1194")
        logs.add("WARNING: Compression for receiving enabled. Compression has been used in the past to break encryption.")
        logs.add("[state] AUTH ")
        logs.add("Initialization Sequence Completed")
        logs.add("[state] CONNECTED SUCCESS")
        logs.add("Error: something went wrong (example)")

        func save(_ view: some View, size: NSSize?, name: String, scheme: NSAppearance.Name) {
            let bg = scheme == .darkAqua ? Color(white: 0.16) : Color(white: 0.96)
            let host = NSHostingView(rootView: view.background(bg))
            host.appearance = NSAppearance(named: scheme)
            let fit = host.fittingSize
            host.frame = NSRect(origin: .zero, size: size ?? fit)
            let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            win.appearance = host.appearance
            win.contentView = host
            win.backgroundColor = scheme == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.96, alpha: 1)
            host.layoutSubtreeIfNeeded()
            host.display()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let pv = PopoverView(vpn: vpn, store: store, actions: actions)
        save(pv, size: nil, name: "popover-\(mode)-light", scheme: .aqua)
        save(pv, size: nil, name: "popover-\(mode)-dark", scheme: .darkAqua)
        if mode == "connected" {
            save(LogView(logs: logs, vpn: vpn), size: NSSize(width: 700, height: 340), name: "log-light", scheme: .aqua)
        }
        if mode == "glyphs" {
            let kinds: [MenuBarIcon.Kind] = [.idle, .connected, .error, .flow(0), .flow(0.2), .flow(0.4), .flow(0.6), .flow(0.8)]
            let cell: CGFloat = 144
            let sheet = NSImage(size: NSSize(width: cell * CGFloat(kinds.count), height: cell * 2))
            sheet.lockFocus()
            for (row, bg) in [NSColor.white, NSColor(white: 0.12, alpha: 1)].enumerated() {
                bg.setFill()
                NSRect(x: 0, y: cell * CGFloat(1 - row), width: cell * CGFloat(kinds.count), height: cell).fill()
                for (i, k) in kinds.enumerated() {
                    let glyph = MenuBarIcon.image(k)
                    let tinted = NSImage(size: glyph.size, flipped: false) { r in
                        glyph.draw(in: r)
                        (row == 0 ? NSColor.black : NSColor.white).set()
                        r.fill(using: .sourceIn)
                        return true
                    }
                    tinted.draw(in: NSRect(x: cell * CGFloat(i) + 8, y: cell * CGFloat(1 - row) + 8, width: cell - 16, height: cell - 16))
                }
            }
            sheet.unlockFocus()
            if let tiff = sheet.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/glyphs.png"))
            }
        }
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    // MARK: Status item

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            store.reload()
            vpn.refreshEnvironment()
            resizePopover()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            popover.contentViewController?.view.window?.makeKey()
            if ProcessInfo.processInfo.environment["BURROW_DEBUG"] != nil {
                FileHandle.standardError.write(Data("popover shown=\(popover.isShown) size=\(popover.contentSize) fitting=\(popover.contentViewController?.view.fittingSize ?? .zero) btn=\(button.window?.frame ?? .zero)\n".utf8))
            }
        }
    }

    /// NSPopover doesn't track SwiftUI's size on its own here, so size it from the hosted view.
    private func resizePopover() {
        guard let view = popover.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        if size.width > 0, size.height > 0, popover.contentSize != size { popover.contentSize = size }
    }

    private func refreshIcon() {
        animTimer?.invalidate(); animTimer = nil
        switch vpn.state {
        case .disconnected: statusItem.button?.image = MenuBarIcon.image(.idle)
        case .connected: statusItem.button?.image = MenuBarIcon.image(.connected)
        case .failed: statusItem.button?.image = MenuBarIcon.image(.error)
        case .connecting, .disconnecting:
            // ~15 fps loop, one full ring cycle every ~2.4 s.
            animPhase = 0
            statusItem.button?.image = MenuBarIcon.image(.flow(0))
            let t = Timer(timeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.animPhase += 1.0 / 36
                if self.animPhase >= 1 { self.animPhase -= 1 }
                self.statusItem.button?.image = MenuBarIcon.image(.flow(self.animPhase))
            }
            RunLoop.main.add(t, forMode: .common)
            animTimer = t
        }
    }

    private func refreshTooltip() {
        let t = tooltip()
        if statusItem.button?.toolTip != t {
            statusItem.button?.toolTip = t
            if ProcessInfo.processInfo.environment["BURROW_DEBUG"] != nil {
                FileHandle.standardError.write(Data("[tooltip]\n\(t)\n".utf8))
            }
        }
    }

    /// Tunnelblick-style hover text: state, config, addresses, uptime and traffic.
    private func tooltip() -> String {
        let name = vpn.active?.name ?? ""
        switch vpn.state {
        case .disconnected:
            return "Burrow — Not connected"
        case .failed(let m):
            return "Burrow — Connection failed\n\(m)"
        case .connecting(let stage):
            return "Burrow — Connecting to \(name)…\n\(stage)"
        case .disconnecting:
            return "Burrow — Disconnecting \(name)…"
        case .connected:
            let i = vpn.info
            var lines = ["Burrow — Connected to \(name)"]
            if let ip = i.localIP { lines.append("VPN address: \(ip)") }
            if let sv = i.serverIP { lines.append("Server: \(sv)") }
            if let s = i.since { lines.append("Connected for \(Format.duration(Date().timeIntervalSince(s)))") }
            lines.append("↓ \(Format.bytes(i.bytesIn))  (\(Format.rate(i.rateIn)))")
            lines.append("↑ \(Format.bytes(i.bytesOut))  (\(Format.rate(i.rateOut)))")
            return lines.joined(separator: "\n")
        }
    }

    // MARK: Actions

    func showLog() {
        popover.performClose(nil)
        if logWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 440),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "Burrow Log"
            w.contentView = NSHostingView(rootView: LogView(logs: logs, vpn: vpn))
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 480, height: 280)
            w.center()
            logWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        logWindow?.makeKeyAndOrderFront(nil)
    }

    func importConfig() {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Import OpenVPN configuration"
        panel.prompt = "Import"
        panel.allowedContentTypes = [.init(filenameExtension: "ovpn") ?? .data, .init(filenameExtension: "conf") ?? .data]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do {
                let (cfg, warnings) = try store.importConfig(from: url)
                logs.add("[burrow] Imported “\(cfg.name)”")
                warnings.forEach { logs.add("[burrow] Warning: \($0)") }
            } catch {
                logs.add("[burrow] Import failed for \(url.lastPathComponent): \(error.localizedDescription)")
                let a = NSAlert()
                a.messageText = "Import failed"
                a.informativeText = error.localizedDescription
                a.runModal()
            }
        }
    }

    func remove(_ cfg: VPNConfig) {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Remove “\(cfg.name)”?"
        a.informativeText = "The imported copy and any saved credentials will be deleted. Your original files are untouched."
        a.addButton(withTitle: "Remove")
        a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn { store.remove(cfg) }
    }

    // MARK: Launch flags (for scripting/tests)

    private func handleLaunchFlags() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--import"), i + 1 < args.count {
            do {
                let (cfg, warnings) = try store.importConfig(from: URL(fileURLWithPath: args[i + 1]))
                logs.add("[burrow] Imported “\(cfg.name)”")
                warnings.forEach { logs.add("[burrow] Warning: \($0)") }
            } catch { logs.add("[burrow] Import failed: \(error.localizedDescription)") }
        }
        if let i = args.firstIndex(of: "--connect"), i + 1 < args.count,
           let cfg = store.configs.first(where: { $0.name == args[i + 1] }) {
            vpn.connect(cfg)
        }
        if let i = args.firstIndex(of: "--disconnect-after"), i + 1 < args.count, let secs = Double(args[i + 1]) {
            func poll() {
                if vpn.state == .connected {
                    DispatchQueue.main.asyncAfter(deadline: .now() + secs) { self.vpn.quit() }
                } else if case .failed = vpn.state {
                    NSApp.terminate(nil)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { poll() }
                }
            }
            poll()
        }
        if args.contains("--show-popover") {
            popover.behavior = .applicationDefined   // stays open for screenshots
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { self.togglePopover(nil) }
        }
    }
}
