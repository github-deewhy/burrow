import AppKit

struct CredentialAnswer {
    var username: String
    var password: String
    var remember: Bool
}

/// Modal credentials dialog (AppKit, so it works from a menu-bar-only app). Call on the main thread.
func askCredentials(title: String, message: String, askUsername: Bool,
                    preset: Keychain.Credentials? = nil) -> CredentialAnswer? {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")

    let user = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    user.placeholderString = "Username"
    user.stringValue = preset?.username ?? ""
    let pass = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    pass.placeholderString = "Password"
    let remember = NSButton(checkboxWithTitle: "Remember in Keychain", target: nil, action: nil)
    remember.state = .on

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    if askUsername { stack.addArrangedSubview(user) }
    stack.addArrangedSubview(pass)
    if askUsername { stack.addArrangedSubview(remember) }
    stack.frame = NSRect(x: 0, y: 0, width: 260, height: askUsername ? 24 + 24 + 22 + 16 : 24)
    alert.accessoryView = stack
    alert.window.initialFirstResponder = askUsername && user.stringValue.isEmpty ? user : pass

    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return CredentialAnswer(username: user.stringValue, password: pass.stringValue,
                            remember: askUsername && remember.state == .on)
}
