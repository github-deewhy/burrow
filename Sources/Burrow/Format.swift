import Foundation
import SwiftUI

enum Format {
    static func bytes(_ n: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(n, UInt64(Int64.max))), countStyle: .binary)
    }

    static func rate(_ bps: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bps), countStyle: .binary) + "/s"
    }

    static func duration(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval))
        let (h, m, sec) = (s / 3600, (s % 3600) / 60, s % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }
}

extension VPNManager.State {
    var tint: Color {
        switch self {
        case .connected: return Color(red: 0.20, green: 0.83, blue: 0.55)
        case .connecting, .disconnecting: return Color(red: 1.0, green: 0.70, blue: 0.20)
        case .failed: return Color(red: 1.0, green: 0.36, blue: 0.40)
        case .disconnected: return Color.secondary
        }
    }

    var title: String {
        switch self {
        case .connected: return "Connected"
        case .connecting: return "Connecting…"
        case .disconnecting: return "Disconnecting…"
        case .failed: return "Connection failed"
        case .disconnected: return "Not connected"
        }
    }
}
