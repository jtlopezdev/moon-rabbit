enum TerminalForeground: Equatable {
    case inactive
    case shell
    case job
    case unknown
}

enum TerminalClosePolicy {
    static func foreground(shellGroup: Int32, terminalGroup: Int32?) -> TerminalForeground {
        guard shellGroup > 0, let terminalGroup, terminalGroup > 0 else { return .unknown }
        return shellGroup == terminalGroup ? .shell : .job
    }

    static func requiresConfirmation(foreground: TerminalForeground, needsInput: Bool) -> Bool {
        foreground != .inactive && (needsInput || foreground != .shell)
    }
}
