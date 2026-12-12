import AppKit

@MainActor
func waitFor(
    _ description: String, timeout: Duration = .seconds(5), until condition: () throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while try !condition() {
        guard ContinuousClock.now < deadline else { throw WaitFailure.timeout(description) }
        try await Task.sleep(for: .milliseconds(20))
    }
}

enum WaitFailure: Error, Equatable {
    case timeout(String)
    case shellExited(String)
}

@MainActor
func runAppTerminationLoop(until finished: () -> Bool) {
    let timer = Timer(timeInterval: 0.02, repeats: true) { _ in }
    let runLoop = RunLoop.main
    runLoop.add(timer, forMode: .modalPanel)
    defer { timer.invalidate() }
    let deadline = ContinuousClock.now + .seconds(5)
    while !finished() && ContinuousClock.now < deadline {
        runLoop.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.05))
    }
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
