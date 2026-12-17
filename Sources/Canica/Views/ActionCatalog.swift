import CanicaCore

/// A piece of interface text: either a key to look up in the strings files, or text shown as is.
enum LocalizedTitle: Equatable {
    case key(String)
    case verbatim(String)
}

/// The actions the picker offers, how they are grouped and what they are called. The English text
/// is the localization key.
enum ActionCatalog {
    struct Group: Equatable {
        /// Localization key of the heading. The group of the default has none.
        let title: String?
        let actions: [Action]
    }

    static let groups: [Group] = [
        Group(title: nil, actions: [.passThrough]),
        Group(title: "Desktops and windows",
              actions: [.missionControl, .appExpose, .showDesktop, .previousDesktop, .nextDesktop]),
        Group(title: "Navigation", actions: [.browserBack, .browserForward]),
        Group(title: "Media",
              actions: [.volumeUp, .volumeDown, .mute, .playPause, .nextTrack, .previousTrack]),
    ]

    /// The name in the action list.
    static func listTitle(for action: Action) -> LocalizedTitle {
        switch action {
        case .passThrough: .key("Default")
        case .missionControl: .key("Mission Control")
        case .appExpose: .key("App Exposé")
        case .showDesktop: .key("Show Desktop")
        case .previousDesktop: .key("Previous Desktop")
        case .nextDesktop: .key("Next Desktop")
        case .browserBack: .key("Browser Back")
        case .browserForward: .key("Browser Forward")
        case .volumeUp: .key("Volume Up")
        case .volumeDown: .key("Volume Down")
        case .mute: .key("Mute")
        case .playPause: .key("Play/Pause")
        case .nextTrack: .key("Next Track")
        case .previousTrack: .key("Previous Track")
        case .shortcut(let combo): .verbatim(combo.display)
        }
    }

    /// The name under a control. Without an action the button keeps doing what macOS does.
    static func labelTitle(for action: Action) -> LocalizedTitle {
        action == .passThrough ? .key("Nothing assigned") : listTitle(for: action)
    }

    static func title(for control: Control) -> String {
        switch control {
        case .wheelClick: "Wheel click"
        case .back: "Back"
        case .forward: "Forward"
        case .tiltLeft: "Tilt left"
        case .tiltRight: "Tilt right"
        }
    }
}
