import Foundation

/// Rolling in-memory log shown in the log window. Always mutated on the main thread.
final class LogStore: ObservableObject {
    @Published private(set) var lines: [String] = []
    private let maxLines = 5000

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func add(_ text: String, at date: Date = Date()) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.add(text, at: date) }
            return
        }
        let stamp = Self.fmt.string(from: date)
        let new = text.split(separator: "\n", omittingEmptySubsequences: true).map { "\(stamp)  \($0)" }
        new.forEach { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }  // also visible when launched from a terminal
        lines.append(contentsOf: new)
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
    }

    func clear() {
        lines.removeAll()
    }

    var text: String { lines.joined(separator: "\n") }
}
