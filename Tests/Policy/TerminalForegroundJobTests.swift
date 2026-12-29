import Testing

@testable import MoonRabbit

struct TerminalForegroundJobTests {
    @Test(arguments: [(10, true, 12), (25, false, 25)])
    func watchesTheShellItselfOrTheForegroundJobLeader(group: Int32, shell: Bool, leader: Int32) {
        let job = TerminalForegroundJob(shellPID: 12, shellGroup: 10, group: group)
        #expect(job.isShell == shell)
        #expect(job.leaderPID == leader)
    }
}
