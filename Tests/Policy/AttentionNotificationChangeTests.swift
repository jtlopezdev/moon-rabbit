import Testing

@testable import MoonRabbit

struct AttentionNotificationChangeTests {
    @Test(arguments: [false, true])
    func onlyNewEpisodesRequestDeliveryInTheBackground(inBackground: Bool) {
        func change(from old: UInt64?, to new: UInt64?) -> AttentionNotificationChange {
            .reconcile(from: old, to: new, inBackground: inBackground)
        }
        #expect(change(from: nil, to: nil) == .unchanged)
        #expect(change(from: 1, to: 1) == .unchanged)
        #expect(change(from: 1, to: nil) == .clear)
        #expect(change(from: nil, to: 2) == .observe(episode: 2, deliver: inBackground))
        #expect(change(from: 1, to: 2) == .observe(episode: 2, deliver: inBackground))
    }
}
