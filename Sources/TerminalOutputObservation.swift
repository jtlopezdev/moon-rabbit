import Synchronization

@MainActor
final class TerminalOutputObservation {
    typealias OutputHook = @Sendable () -> Void

    private final class Ticket: Sendable {
        let signaled = Atomic(false)
    }

    private let setHook: (OutputHook?) -> Void
    private var ticket: Ticket?

    init(setHook: @escaping (OutputHook?) -> Void) {
        self.setHook = setHook
    }

    func watch(_ onOutput: (@MainActor () -> Void)?) {
        guard let onOutput else { return cancel() }
        guard ticket == nil else { return }
        let ticket = Ticket()
        self.ticket = ticket
        setHook { [weak self] in
            // Only the first parse batch needs to schedule work on the main actor.
            guard !ticket.signaled.exchange(true, ordering: .relaxed) else { return }
            Task { @MainActor in self?.deliver(ticket, onOutput: onOutput) }
        }
    }

    private func deliver(_ received: Ticket, onOutput: @MainActor () -> Void) {
        // The tab may have been selected and hidden again since this batch was parsed.
        guard ticket === received else { return }
        cancel()
        onOutput()
    }

    private func cancel() {
        guard ticket != nil else { return }
        ticket = nil
        setHook(nil)
    }
}
