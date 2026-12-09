import Testing

@testable import MoonRabbit

struct AttentionNotificationChangeTests {
    @Test(arguments: [false, true])
    func unchangedEpisodesLeaveDeliveryAlone(inBackground: Bool) {
        #expect(
            AttentionNotificationChange.reconcile(from: nil, to: nil, inBackground: inBackground)
                == .unchanged)
        #expect(
            AttentionNotificationChange.reconcile(from: 1, to: 1, inBackground: inBackground)
                == .unchanged)
    }

    @Test(arguments: [false, true])
    func clearingAnEpisodeWithdrawsItsDelivery(inBackground: Bool) {
        #expect(
            AttentionNotificationChange.reconcile(from: 1, to: nil, inBackground: inBackground)
                == .clear)
    }

    @Test(arguments: [nil, 1] as [UInt64?], [false, true])
    func newEpisodesAreObservedAndOnlyDeliveredInTheBackground(
        previous: UInt64?, inBackground: Bool
    ) {
        #expect(
            AttentionNotificationChange.reconcile(from: previous, to: 2, inBackground: inBackground)
                == .observe(episode: 2, deliver: inBackground))
    }
}
