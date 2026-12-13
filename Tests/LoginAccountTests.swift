import Foundation
import Testing

@testable import MoonRabbit

struct LoginAccountTests {
    @Test
    func buildsALoginPlanForTheCurrentAccount() {
        let plan = startupLaunchPlan()
        #expect(plan.directory == FileManager.default.homeDirectoryForCurrentUser.path)
        #expect(FileManager.default.isExecutableFile(atPath: plan.executable))
        #expect(plan.argumentZero == "-\(URL(filePath: plan.executable).lastPathComponent)")
    }

    @Test
    func acceptsAnExecutableLoginShell() {
        let plan = LoginAccount.launchPlan(shell: "/bin/sh", homeDirectory: "/home")
        #expect(plan.executable == "/bin/sh")
        #expect(plan.argumentZero == "-sh")
        #expect(plan.directory == "/home")
    }

    @Test
    func acceptsASymlinkToAnExecutableLoginShell() throws {
        let fileManager = FileManager.default
        let link = fileManager.temporaryDirectory.appending(path: "shell link=\(UUID())")
        try fileManager.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/bin/sh"))
        defer { try? fileManager.removeItem(at: link) }

        let plan = LoginAccount.launchPlan(shell: link.path, homeDirectory: "/home")
        #expect(plan.executable == link.path)
        #expect(plan.environment["SHELL"] == link.path)
        #expect(plan.argumentZero == "-\(link.lastPathComponent)")
    }

    @Test(
        arguments: [nil, "sh", "/bin", "/bin/sh/moon-rabbit-missing-shell", "/bin/sh\0suffix"]
            as [String?])
    func usesTheSystemShellWhenTheConfiguredPathIsUnavailable(shell: String?) {
        let plan = LoginAccount.launchPlan(shell: shell, homeDirectory: "/home")
        #expect(plan == ShellLaunchPlan.login(shell: nil, homeDirectory: "/home"))
    }

    @Test
    func rejectsANonExecutableFile() throws {
        let fileManager = FileManager.default
        let file = fileManager.temporaryDirectory.appending(path: UUID().uuidString)
        try Data().write(to: file, options: .withoutOverwriting)
        defer { try? fileManager.removeItem(at: file) }
        let plan = LoginAccount.launchPlan(shell: file.path, homeDirectory: "/home")
        #expect(plan.executable == "/bin/zsh")
    }
}
