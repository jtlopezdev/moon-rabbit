import Testing

@testable import MoonRabbit

struct TerminalForegroundJobTests {
    @Test
    func watchTheShellEvenWhenAnotherProcessLeadsItsGroup() {
        let job = TerminalForegroundJob(shellPID: 12, shellGroup: 10, group: 10)
        #expect(job.isShell)
        #expect(job.leaderPID == 12)
    }

    @Test
    func watchTheForegroundGroupLeaderWhenAJobHasTheTerminal() {
        let job = TerminalForegroundJob(shellPID: 12, shellGroup: 10, group: 25)
        #expect(!job.isShell)
        #expect(job.leaderPID == 25)
    }
}
