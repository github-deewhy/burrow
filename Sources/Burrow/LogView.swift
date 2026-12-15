import AppKit
import SwiftUI

struct LogView: View {
    @ObservedObject var logs: LogStore
    @ObservedObject var vpn: VPNManager

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(vpn.state.tint).frame(width: 10, height: 10)
                    .shadow(color: vpn.state.tint.opacity(0.8), radius: 4)
                VStack(alignment: .leading, spacing: 0) {
                    Text(vpn.state.title).font(.system(size: 13, weight: .semibold))
                    Text(vpn.statusText).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { copy() } label: { Label("Copy", systemImage: "doc.on.doc") }
                Button { logs.clear() } label: { Label("Clear", systemImage: "trash") }
            }
            .buttonStyle(.bordered).controlSize(.small)
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(logs.lines.enumerated()), id: \.offset) { i, line in
                            row(line).id(i)
                        }
                    }
                    .padding(12)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .onChange(of: logs.lines.count) { n in
                    if n > 0 { proxy.scrollTo(n - 1, anchor: .bottom) }
                }
            }
        }
    }

    private func row(_ line: String) -> some View {
        let stamp = String(line.prefix(8))
        let body = String(line.dropFirst(10))
        return (Text(stamp + "  ").foregroundColor(.secondary) + Text(body).foregroundColor(color(for: body)))
            .font(.system(size: 11.5, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(for s: String) -> Color {
        let l = s.lowercased()
        if l.contains("error") || l.contains("fatal") || l.contains("failed") { return .red }
        if l.contains("warning") || l.contains("deprecated") { return .orange }
        if s.hasPrefix("[state]") { return .accentColor }
        if s.hasPrefix("[burrow]") { return .purple }
        if l.contains("initialization sequence completed") { return .green }
        return .primary
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(logs.text, forType: .string)
    }
}
