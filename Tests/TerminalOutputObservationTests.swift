import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func cancellingAnOutputWatchDiscardsItsQueuedBatchAfterRearming() async throws {
        var hook: TerminalOutputObservation.OutputHook?
        var installations: [Bool] = []
        let observation = TerminalOutputObservation {
            hook = $0
            installations.append($0 != nil)
        }
        var deliveries: [String] = []
        observation.watch { deliveries.append("old") }
        let old = try #require(hook)
        old()
        observation.watch(nil)
        observation.watch(nil)
        observation.watch { deliveries.append("new") }
        observation.watch { deliveries.append("duplicate") }
        let new = try #require(hook)
        old()
        new()
        new()
        try await waitFor("one current output delivery") { hook == nil }
        #expect(deliveries == ["new"])
        #expect(installations == [true, false, true, false])
    }

    @Test
    func outputWatchFiresOnceForChildOutputUntilRearmed() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        var deliveries = 0
        session.watchForOutput { deliveries += 1 }
        session.launch(
            shellFixture(
                #"""
                printf 'ready\n'
                while IFS= read -r word; do printf 'received-%s\n' "$word"; done
                """#))
        try await waitFor("the initial child output") { deliveries == 1 }
        terminal.send(txt: "first\n")
        try await waitFor("output beyond the first delivery") {
            String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("received-first")
        }
        #expect(deliveries == 1)
        session.watchForOutput { deliveries += 1 }
        terminal.send(txt: "second\n")
        try await waitFor("the rearmed output watch") { deliveries == 2 }
        session.watchForOutput { Issue.record("Output delivered after session close") }
        session.close()
        session.watchForOutput { Issue.record("Closed session accepted a new watch") }
    }
}
