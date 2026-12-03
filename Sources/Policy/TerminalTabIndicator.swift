enum TerminalTabIndicator {
    case needsInput
    case unread

    var label: String {
        switch self {
        case .needsInput: "Needs Input"
        case .unread: "New output"
        }
    }
}

func terminalTabIndicator(needsInput: Bool, hasUnreadOutput: Bool) -> TerminalTabIndicator? {
    if needsInput { return .needsInput }
    return hasUnreadOutput ? .unread : nil
}
