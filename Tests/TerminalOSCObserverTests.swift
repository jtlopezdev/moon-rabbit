import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func oscObserversReceiveTheirOwnBoundedPrefixWithoutChangingOrder() async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer { _ = terminal.updateUiClosed() }
        let short = OSCObserverProbe()
        let medium = OSCObserverProbe()
        let full = OSCObserverProbe()
        let one = terminal.observeOscEvents(codes: [99], payloadPrefixLimit: 4, short.record)
        let two = terminal.observeOscEvents(codes: [99], payloadPrefixLimit: 8, medium.record)
        let observeUnbounded = terminal.observeOscEvents(codes:_:)
        let all = observeUnbounded([99], full.record)
        defer { withExtendedLifetime([one, two, all]) {} }

        terminal.feedSender.feed(text: "\u{1B}]99;abcd\u{7}\u{1B}]99;abcdefghijk\u{1B}\\")
        try await waitFor("both reports to reach all OSC observers") { full.payloads.count == 2 }
        #expect(short.payloads == ["abcd", "abcde"])
        #expect(medium.payloads == ["abcd", "abcdefghi"])
        #expect(full.payloads == ["abcd", "abcdefghijk"])
        one.cancel()
        terminal.feedSender.feed(text: "\u{1B}]99;after cancel\u{7}")
        try await waitFor("the OSC observer fence") { full.payloads.count == 3 }
        #expect(short.payloads.count == 2)
        #expect(medium.payloads.last == "after can")
    }
}

private final class OSCObserverProbe: Sendable {
    private let recorded = Mutex<[String]>([])
    var payloads: [String] { recorded.withLock { $0 } }

    func record(_ event: TerminalOscEvent) {
        recorded.withLock { $0.append(String(decoding: event.payload, as: UTF8.self)) }
    }
}
