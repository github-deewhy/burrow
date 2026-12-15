import Foundation

/// Runs a shell command as root through the standard macOS administrator prompt.
enum Admin {
    /// - Parameter prompt: Text shown in the macOS password dialog (explains *why* it is needed).
    static func run(_ command: String, prompt: String, completion: @escaping (Int32, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = [
                "-e", "on run argv",
                "-e", "do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges",
                "-e", "end run",
                command, prompt,
            ]
            let errPipe = Pipe()
            p.standardError = errPipe
            p.standardOutput = Pipe()
            do { try p.run() } catch {
                DispatchQueue.main.async { completion(-1, error.localizedDescription) }
                return
            }
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let err = String(decoding: errData, as: UTF8.self)
            DispatchQueue.main.async { completion(p.terminationStatus, err) }
        }
    }

    static func isCancel(_ stderr: String) -> Bool {
        stderr.contains("-128") || stderr.localizedCaseInsensitiveContains("User canceled")
    }

    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
