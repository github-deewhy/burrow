import AppKit

// Plain AppKit entry point: the UI is a status item + SwiftUI popover (see AppDelegate).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
