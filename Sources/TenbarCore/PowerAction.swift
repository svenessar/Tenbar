public enum PowerAction: String, CaseIterable, Identifiable, Sendable {
    case lock, sleep, logOut, restart, shutDown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lock: "Sperren"
        case .sleep: "Energie sparen"
        case .logOut: "Abmelden"
        case .restart: "Neu starten"
        case .shutDown: "Herunterfahren"
        }
    }

    public var symbol: String {
        switch self {
        case .lock: "lock.fill"
        case .sleep: "moon.fill"
        case .logOut: "rectangle.portrait.and.arrow.right"
        case .restart: "arrow.clockwise"
        case .shutDown: "power"
        }
    }

    public var needsConfirmation: Bool {
        switch self {
        case .logOut, .restart, .shutDown: true
        case .lock, .sleep: false
        }
    }

    /// Session-ending actions: macOS must not reopen the apps afterwards.
    public var endsSession: Bool {
        switch self {
        case .logOut, .restart, .shutDown: true
        case .lock, .sleep: false
        }
    }

    public var appleScript: String {
        switch self {
        case .lock: #"tell application "System Events" to keystroke "q" using {control down, command down}"#
        case .sleep: #"tell application "System Events" to sleep"#
        case .logOut: #"tell application "System Events" to log out"#
        case .restart: #"tell application "System Events" to restart"#
        case .shutDown: #"tell application "System Events" to shut down"#
        }
    }
}

/// What the start menu's power button does: show the menu or run one entry right away.
public enum PowerButtonMode: Hashable, Sendable {
    case menu
    case action(PowerAction)
    case quit

    public init(rawValue: String) {
        switch rawValue {
        case "quit": self = .quit
        default: self = PowerAction(rawValue: rawValue).map(PowerButtonMode.action) ?? .menu
        }
    }

    public var rawValue: String {
        switch self {
        case .menu: "menu"
        case .action(let action): action.rawValue
        case .quit: "quit"
        }
    }

    public static var allCases: [PowerButtonMode] {
        [.menu] + PowerAction.allCases.map(PowerButtonMode.action) + [.quit]
    }
}
