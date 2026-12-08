import Testing

@testable import MoonRabbit

struct TerminalHistoryPolicyTests {
    @Test(arguments: [UInt8(0), 1, 17, 127, 255])
    func onlyNonzeroExitStatusesAreFailures(status: UInt8) {
        #expect(TerminalHistory.isFailure(exitStatus: status) == (status > 0))
    }
}
