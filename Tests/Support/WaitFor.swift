/// Poll a live predicate at its call site. For instance, checking both focus
/// and visibility together must never accept samples from different turns.
@MainActor
func eventually(
    _ condition: @autoclosure () throws -> Bool, context: String = #function,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    try await poll(
        .seconds(5), read: condition, until: { $0 },
        failure: { _ in "Condition in \(context) at \(sourceLocation)" })
}

/// Read both sides on every attempt. On timeout report the last pair we compared,
/// without reading either property again or retaining values across a suspension.
@MainActor
func eventually<Value: Equatable>(
    _ observed: @autoclosure () -> Value, equals target: @autoclosure () -> Value,
    timeout: Duration = .seconds(5), sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    try await poll(
        timeout, read: { (observed(), target()) }, until: { $0.0 == $0.1 },
        failure: { "Expected \($0.1), last saw \($0.0) at \(sourceLocation)" })
}

@MainActor
func expectOutput(
    _ marker: String, in transcript: @autoclosure () -> String,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    try await poll(
        .seconds(5), read: transcript, until: { $0.contains(marker) },
        failure: { _ in "Output containing \(String(reflecting: marker)) at \(sourceLocation)" })
}

@MainActor
func waitFor(
    _ description: String, timeout: Duration = .seconds(5), until condition: () throws -> Bool
) async throws {
    try await poll(timeout, read: condition, until: { $0 }, failure: { _ in description })
}

@MainActor
private func poll<Value>(
    _ timeout: Duration, read: () throws -> Value, until matches: (Value) -> Bool,
    failure: (Value) -> String
) async throws {
    let deadline = ContinuousClock.now + timeout
    // A queued main-actor callback often finishes on the first suspension.
    // Back off to the usual polling interval for slower child processes.
    var delay = 1
    while true {
        do {
            let sample = try read()
            if matches(sample) { return }
            guard ContinuousClock.now < deadline else { throw WaitFailure.timeout(failure(sample)) }
        }
        try await Task.sleep(for: .milliseconds(delay))
        delay = min(20, delay * 2)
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
