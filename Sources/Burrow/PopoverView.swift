import SwiftUI

struct PopoverActions {
    var connect: (VPNConfig) -> Void
    var disconnect: () -> Void
    var importConfig: () -> Void
    var showLog: () -> Void
    var reveal: (VPNConfig) -> Void
    var forget: (VPNConfig) -> Void
    var remove: (VPNConfig) -> Void
    var quit: () -> Void
    var installOpenVPN: () -> Void
    var recheck: () -> Void
    var setupHelper: () -> Void
    var removeHelper: () -> Void
}

struct PopoverView: View {
    @ObservedObject var vpn: VPNManager
    @ObservedObject var store: ConfigStore
    let actions: PopoverActions
    @AppStorage("lastConfig") private var lastConfig = ""

    private var preferred: VPNConfig? {
        store.configs.first { $0.name == lastConfig } ?? store.configs.first
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            if !vpn.openVPNPresent { requirementsBanner }
            hero
            if vpn.state == .connected { stats.transition(.opacity.combined(with: .move(edge: .top))) }
            configList
            footer
        }
        .padding(16)
        .frame(width: 348)
        .animation(.easeInOut(duration: 0.25), value: vpn.state)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 22, height: 22)
            Text("Burrow").font(.system(size: 15, weight: .semibold, design: .rounded))
            Spacer()
            Text("v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(.secondary.opacity(0.15)))
        }
    }

    // MARK: Requirements

    private var requirementsBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("OpenVPN is required", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
            Text(vpn.brewPresent
                 ? "Burrow uses the OpenVPN program, which isn't installed yet. Install it with Homebrew; Terminal will show the progress."
                 : "Burrow uses the OpenVPN program, installed with Homebrew — which isn't on this Mac yet. Install Homebrew first, then come back.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(action: actions.installOpenVPN) {
                    Label(vpn.brewPresent ? "Install OpenVPN" : "Get Homebrew", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(PillButtonStyle(color: .orange.opacity(0.85), foreground: .white))
                Button(action: actions.recheck) { Text("Check again").frame(maxWidth: .infinity) }
                    .buttonStyle(PillButtonStyle(color: Color.primary.opacity(0.10), foreground: .primary))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.orange.opacity(0.35)))
    }

    // MARK: Hero status card

    private var hero: some View {
        let tint = vpn.state.tint
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                StatusOrb(state: vpn.state)
                VStack(alignment: .leading, spacing: 3) {
                    Text(vpn.state.title).font(.system(size: 19, weight: .bold, design: .rounded))
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            primaryButton
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0.06)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(tint.opacity(0.35), lineWidth: 1)
        )
    }

    private var subtitle: String {
        switch vpn.state {
        case .connected:
            let server = vpn.info.serverIP.map { " · \($0)" } ?? ""
            return (vpn.active?.name ?? "") + server
        case .connecting(let stage): return "\(vpn.active?.name ?? "")\n\(stage)"
        case .disconnecting: return vpn.active?.name ?? ""
        case .failed(let msg): return msg
        case .disconnected:
            return store.configs.isEmpty ? "Import a .ovpn file to get started" : "Ready — \(preferred?.name ?? "")"
        }
    }

    @ViewBuilder private var primaryButton: some View {
        switch vpn.state {
        case .connected, .connecting:
            Button(action: actions.disconnect) {
                Label("Disconnect", systemImage: "xmark.circle.fill").frame(maxWidth: .infinity)
            }.buttonStyle(PillButtonStyle(color: Color.primary.opacity(0.10), foreground: .primary))
        case .disconnecting:
            Button {} label: { Label("Disconnecting…", systemImage: "hourglass").frame(maxWidth: .infinity) }
                .buttonStyle(PillButtonStyle(color: Color.primary.opacity(0.06), foreground: .secondary)).disabled(true)
        case .disconnected, .failed:
            Button {
                if let c = preferred { actions.connect(c) } else { actions.importConfig() }
            } label: {
                Label(preferred == nil ? "Import Configuration…" : "Connect",
                      systemImage: preferred == nil ? "square.and.arrow.down" : "bolt.fill")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(PillButtonStyle(color: Color(red: 0.36, green: 0.30, blue: 0.98), foreground: .white))
        }
    }

    // MARK: Live stats

    private var stats: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let i = vpn.info
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                StatTile(icon: "clock", label: "Duration",
                         value: i.since.map { Format.duration(ctx.date.timeIntervalSince($0)) } ?? "—")
                StatTile(icon: "network", label: "VPN address", value: i.localIP ?? "—")
                StatTile(icon: "arrow.down.circle.fill", label: "Download", value: Format.bytes(i.bytesIn),
                         detail: Format.rate(i.rateIn), tint: .green)
                StatTile(icon: "arrow.up.circle.fill", label: "Upload", value: Format.bytes(i.bytesOut),
                         detail: Format.rate(i.rateOut), tint: .blue)
            }
        }
    }

    // MARK: Config list

    private var configList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CONFIGURATIONS").font(.system(size: 10, weight: .semibold)).tracking(0.8)
                .foregroundStyle(.secondary).padding(.leading, 4)
            if store.configs.isEmpty {
                Text("No configurations yet.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(store.configs) { cfg in
                            ConfigRow(cfg: cfg, vpn: vpn, hasLogin: store.savedLogins.contains(cfg.name), actions: actions) { lastConfig = cfg.name }
                        }
                    }
                }
                .frame(height: min(CGFloat(store.configs.count) * 52, 208))
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            FooterButton(title: "Import", icon: "plus", action: actions.importConfig)
            FooterButton(title: "Log", icon: "text.alignleft", action: actions.showLog)
            Menu {
                if vpn.helperInstalled {
                    Button("Remove VPN Access…", action: actions.removeHelper)
                } else {
                    Button("Set Up VPN Access…", action: actions.setupHelper)
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Color.secondary.opacity(0.10)))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Spacer()

            FooterButton(title: "Quit", icon: "power", action: actions.quit)
        }
    }
}

// MARK: - Components

/// Minimal stand-in for `@State` (the SwiftUI macro plugin isn't available with Command Line Tools only).
final class Box<T>: ObservableObject {
    @Published var value: T
    init(_ v: T) { value = v }
}

struct StatusOrb: View {
    let state: VPNManager.State
    @StateObject private var pulse = Box(false)

    var body: some View {
        let tint = state.tint
        let busy: Bool = { if case .connecting = state { return true }; return state == .disconnecting }()
        ZStack {
            Circle().stroke(tint.opacity(0.35), lineWidth: 2)
                .scaleEffect(pulse.value ? 1.45 : 1).opacity(pulse.value ? 0 : 0.9)
            Circle().fill(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.55)],
                                         startPoint: .top, endPoint: .bottom))
                .shadow(color: tint.opacity(0.55), radius: 10, y: 2)
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: 52, height: 52)
        .onAppear { restart(busy) }
        .onChange(of: busy) { restart($0) }
        .onChange(of: state) { _ in restart(busy) }
    }

    private var symbol: String {
        switch state {
        case .connected: return "lock.fill"
        case .connecting, .disconnecting: return "arrow.triangle.2.circlepath"
        case .failed: return "exclamationmark"
        case .disconnected: return "lock.open.fill"
        }
    }

    private func restart(_ busy: Bool) {
        pulse.value = false
        guard busy || state == .connected else { return }
        withAnimation(.easeOut(duration: busy ? 1.1 : 2.4).repeatForever(autoreverses: false)) { pulse.value = true }
    }
}

struct StatTile: View {
    let icon: String
    let label: String
    let value: String
    var detail: String? = nil
    var tint: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
                Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }
            Text(value).font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(detail ?? " ").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.secondary.opacity(0.10)))
    }
}

struct ConfigRow: View {
    let cfg: VPNConfig
    @ObservedObject var vpn: VPNManager
    let hasLogin: Bool
    let actions: PopoverActions
    let onUse: () -> Void
    @StateObject private var hover = Box(false)

    private var isActive: Bool { vpn.active?.name == cfg.name && !vpn.isIdle }

    var body: some View {
        Button {
            if isActive { actions.disconnect() } else if vpn.isIdle { onUse(); actions.connect(cfg) }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill((isActive ? vpn.state.tint : Color.secondary).opacity(0.18))
                    Image(systemName: isActive ? "lock.shield.fill" : "shield")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isActive ? vpn.state.tint : Color.secondary)
                }.frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 1) {
                    Text(cfg.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(detail).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                trailing
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isActive ? vpn.state.tint.opacity(0.14) : (hover.value ? Color.secondary.opacity(0.14) : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!vpn.isIdle && !isActive)
        .opacity(!vpn.isIdle && !isActive ? 0.45 : 1)
        .onHover { hover.value = $0 }
        .contextMenu {
            if cfg.needsAuth { Button("Forget Saved Credentials") { actions.forget(cfg) } }
            Button("Reveal in Finder") { actions.reveal(cfg) }
            Button("Remove…") { actions.remove(cfg) }.disabled(isActive)
        }
    }

    private var detail: String {
        if isActive { return vpn.state.title }
        return cfg.needsAuth ? (hasLogin ? "Login saved in Keychain" : "Asks for login") : "Certificate login"
    }

    @ViewBuilder private var trailing: some View {
        if isActive {
            if case .connecting = vpn.state { ProgressView().controlSize(.small) }
            else { Image(systemName: "checkmark.circle.fill").foregroundStyle(vpn.state.tint) }
        } else if hover.value && vpn.isIdle {
            Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

struct FooterButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Color.secondary.opacity(hover.value ? 0.20 : 0.10)))
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
    }
}

struct PillButtonStyle: ButtonStyle {
    let color: Color
    let foreground: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.vertical, 9)
            .background(Capsule().fill(color))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
