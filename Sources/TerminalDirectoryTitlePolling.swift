@MainActor
final class TerminalDirectoryTitlePolling {
    private let wait: @MainActor () async throws -> Void
    private var task: Task<Void, Never>?

    init(wait: @escaping @MainActor () async throws -> Void) {
        self.wait = wait
    }

    deinit { task?.cancel() }

    func start(_ refresh: @escaping @MainActor () -> Bool) -> Bool {
        guard task == nil else { return false }
        task = Task { [weak self, wait] in
            defer {
                if !Task.isCancelled { self?.task = nil }
            }
            do {
                repeat {
                    try Task.checkCancellation()
                    try await wait()
                } while !Task.isCancelled && refresh()
            } catch {
                return
            }
        }
        return true
    }

    func suspend() {
        task?.cancel()
        task = nil
    }
}
