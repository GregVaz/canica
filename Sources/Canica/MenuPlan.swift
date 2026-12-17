/// What the menu bar menu shows, as data. `AppController` turns it into menu items every time the
/// menu opens, so it never shows a stale state.
struct MenuPlan {
    enum Entry: Equatable {
        case status(ConnectionLine)
        case pause(isPaused: Bool)
        case openWindow
        case openAtLogin(isOn: Bool)
        case loginNote(LoginItemModel.Problem)
        case quit
        case separator
    }

    let entries: [Entry]

    init(connection: ConnectionLine, isPaused: Bool, loginIsOn: Bool, loginProblem: LoginItemModel.Problem?) {
        var entries: [Entry] = [.status(connection), .separator, .pause(isPaused: isPaused), .openWindow,
                                .openAtLogin(isOn: loginIsOn)]
        if let loginProblem { entries.append(.loginNote(loginProblem)) }
        entries += [.separator, .quit]
        self.entries = entries
    }
}
