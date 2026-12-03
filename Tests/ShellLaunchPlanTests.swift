import Foundation
import Testing

@testable import MoonRabbit

struct ShellLaunchPlanTests {
    @Test
    func usesTheAccountsShellAsALoginShell() {
        let plan = ShellLaunchPlan.login(shell: "/opt/homebrew/bin/fish", homeDirectory: "/home")
        #expect(plan.executable == "/opt/homebrew/bin/fish")
        #expect(plan.arguments.isEmpty)
        #expect(plan.argumentZero == "-fish")
        #expect(plan.directory == "/home")
    }

    @Test(arguments: [nil, "", "fish", "/"] as [String?])
    func fallsBackWhenTheAccountHasNoAbsoluteShell(shell: String?) {
        let plan = ShellLaunchPlan.login(shell: shell, homeDirectory: "/home")
        #expect(plan.executable == "/bin/zsh")
        #expect(plan.arguments.isEmpty)
        #expect(plan.argumentZero == "-zsh")
        #expect(plan.directory == "/home")
    }

    @Test
    func changesOnlyTheStartingDirectoryWhenAvailable() {
        let plan = ShellLaunchPlan(
            executable: "/bin/sh", arguments: ["-i"], argumentZero: "-sh", directory: "/home")
        let moved = plan.startingIn("/tmp/project")
        #expect(moved.executable == plan.executable)
        #expect(moved.arguments == plan.arguments)
        #expect(moved.argumentZero == plan.argumentZero)
        #expect(moved.directory == "/tmp/project")
        #expect(plan.startingIn(nil) == plan)
    }

}

struct LoginAccountTests {
    @Test
    func buildsALoginPlanForTheCurrentAccount() {
        let plan = LoginAccount.launchPlan()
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
        let link = fileManager.temporaryDirectory.appending(path: UUID().uuidString)
        try fileManager.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/bin/sh"))
        defer { try? fileManager.removeItem(at: link) }

        let plan = LoginAccount.launchPlan(shell: link.path, homeDirectory: "/home")
        #expect(plan.executable == link.path)
        #expect(plan.argumentZero == "-\(link.lastPathComponent)")
    }

    @Test(arguments: [nil, "sh", "/bin", "/bin/sh/moon-rabbit-missing-shell"] as [String?])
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
