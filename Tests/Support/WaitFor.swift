import Dispatch

@MainActor
func waitFor(
    _ description: String, timeout: Duration = .seconds(5), until condition: () -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { throw WaitFailure.timeout(description) }
        try await Task.sleep(for: .milliseconds(20))
    }
}

private enum WaitFailure: Error {
    case timeout(String)
}

@MainActor
func drainTerminalCallbacks() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async {
            // Queued title callbacks can schedule a status delivery.
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}
