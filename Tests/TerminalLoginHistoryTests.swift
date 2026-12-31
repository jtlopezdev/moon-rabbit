import Foundation
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        arguments: ["/bin/zsh", "/bin/bash", "/bin/sh/missing"], [nil, "", "/bin/sh"] as [String?])
    func exportsLoginShellToChildPrograms(configured: String, parentShell: String?) async throws {
        let home = try temporaryHome()
        let expected = configured == "/bin/bash" ? "/bin/bash" : "/bin/zsh"
        let profile = expected == "/bin/bash" ? ".bash_profile" : ".zprofile"
        let probe = #"exec /usr/bin/printenv SHELL > "$HOME/observed""# + "\n"
        try probe.write(to: home.appending(path: profile), atomically: true, encoding: .utf8)
        let plan = LoginAccount.launchPlan(shell: configured, homeDirectory: home.path)
            .enablingHistory(.bundled(), zshDirectory: nil)
        var parent = ["HOME": home.path]
        parent["SHELL"] = parentShell
        try await runShellProbe(plan, parentEnvironment: parent)
        let exported = try String(contentsOf: home.appending(path: "observed"), encoding: .utf8)
        #expect(exported == expected + "\n")
    }

    @Test(arguments: [LoginHistoryShell.zsh, .bash])
    func realLoginShellReportsCommandHistory(shell: LoginHistoryShell) async throws {
        let home = try temporaryHome()
        let profile = try shell.writeStartupFiles(in: home)
        let plan = ShellLaunchPlan.login(shell: shell.executable, homeDirectory: home.path)
            .enablingHistory(.bundled(), zshDirectory: profile?.path)
        let (app, terminal) = try AppFixture(plan, home: home).openTerminal()
        try await expectOutput(shell.loginLine, in: terminal.transcript)
        switch shell {
        case .zsh: try await exerciseLoginHistory(in: terminal, app: app)
        case .bash: try await exerciseSystemBashHistory(in: terminal, app: app)
        }
    }

    @Test(arguments: [false, true])
    func bashRespectsThePromptAndDebugTrap(useExistingTrap: Bool) async throws {
        let home = try temporaryHome()
        try writeBashProfile(in: home, useExistingTrap: useExistingTrap)
        let plan = ShellLaunchPlan.login(shell: "/bin/bash", homeDirectory: home.path)
            .enablingHistory(.bundled(), zshDirectory: nil)
        let (app, terminal) = try AppFixture(plan, home: home).openTerminal()
        terminal.send(txt: #"printf 'debug=%s\n' "${debug_owner:-none}"; false | true"# + "\n")
        let expected = useExistingTrap ? "debug=original" : "user-pipeline=1 0"
        let lines = 0..<terminal.terminalDimensions.rows
        try await eventually(terminal.visibleRowsText(lines).contains(expected))
        try app.performHistoryItem("Select Last Command Output")
        #expect(terminal.getSelection() == nil)
        terminal.send(
            txt: #"/bin/bash -c 'printf "child-prompt=<%s>\n" "${PROMPT_COMMAND-}"'"# + "\n")
        try await eventually(terminal.visibleRowsText(lines).contains("child-prompt=<>"))
    }

    private func exerciseLoginHistory(in terminal: LocalProcessTerminalView, app: AppFixture)
        async throws
    {
        terminal.send(txt: #"printf 'fail-output\n'; false"# + "\n")
        try await expectOutput("fail-output", in: terminal.transcript)
        terminal.send(txt: #"printf 'status=%s\n' "$?"; /usr/bin/jot -w 'row-%d' 75"# + "\n")
        try await waitFor("the successful command to complete") {
            let rows = terminal.visibleLines
            return rows.contains("row-75")
                && rows.contains {
                    $0.trimmingCharacters(in: .whitespaces) == "history>"
                }
        }
        try app.performHistoryItem("Select Last Command Output")
        let output = try #require(terminal.getSelection())
        #expect(output.contains("status=1\n"))
        #expect(output.contains("row-75"))
        #expect(!output.contains("fail-output"))
        try app.performHistoryItem("Jump to Last Failed Command")
        #expect(terminal.visibleRowsText(0..<1).first?.contains("printf 'fail-output") == true)
        try app.performHistoryItem("Next Prompt")
        #expect(terminal.visibleRowsText(0..<1).first?.contains("printf 'status=") == true)
    }

    private func exerciseSystemBashHistory(in terminal: LocalProcessTerminalView, app: AppFixture)
        async throws
    {
        terminal.send(txt: "false | true\n")
        terminal.send(
            txt: #"printf 'pipeline=%s\n' "${PIPESTATUS[*]}"; /usr/bin/jot -w 'row-%d' 75"# + "\n")
        try await waitFor("Bash to retain pipeline status and return to its prompt") {
            let text = terminal.transcript
            return text.contains("\npipeline=1 0\n") && text.contains("\nrow-75\nhistory>")
        }
        try app.performHistoryItem("Previous Prompt")
        #expect(terminal.visibleRowsText(0..<1).first?.contains("printf 'pipeline=") == true)
        try await expectPromptContinuesPartialOutput(in: terminal)
    }

    private func writeBashProfile(in home: URL, useExistingTrap: Bool) throws {
        let trap = "trap 'debug_owner=original' DEBUG"
        let prompt = #"PROMPT_COMMAND='printf "user-pipeline=%s\n" "${PIPESTATUS[*]}"'"#
        let setup = useExistingTrap ? trap : prompt
        let contents = "PS1='history> '\n" + setup + "\n" + (try bashHistorySourceCommand()) + "\n"
        try contents.write(
            to: home.appending(path: ".bash_profile"), atomically: true, encoding: .utf8)
    }

    private func expectPromptContinuesPartialOutput(in terminal: LocalProcessTerminalView)
        async throws
    {
        terminal.send(txt: #"printf '%s' 'partial-output'"# + "\n")
        let joined = "partial-outputhistory>"
        try await waitFor("Bash to draw its prompt after output without a newline") {
            let text = terminal.transcript
            return text.contains(joined) || text.contains("partial-output\nhistory>")
        }
        #expect(terminal.transcript.contains(joined))
    }

    func makeLoginHistoryHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        return home
    }
}

enum LoginHistoryShell: String {
    case zsh, bash

    var executable: String { "/bin/" + rawValue }
    var loginLine: String { "login-startup:\(rawValue)" }

    func writeStartupFiles(in home: URL) throws -> URL? {
        switch self {
        case .zsh:
            let profile = home.appending(path: "zsh startup")
            try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: false)
            try write("typeset startup=zshenv", named: ".zshenv", in: profile)
            try write(#"startup=${startup}:profile"#, named: ".zprofile", in: profile)
            try write(
                #"[[ -o login && $startup == zshenv:profile ]] && printf 'login-startup:zsh\n'; PROMPT='history> '"#,
                named: ".zshrc", in: profile)
            return profile
        case .bash:
            let setup = #"shopt -q login_shell && printf 'login-startup:bash\n'; PS1='history> '"#
            try write(setup + "\n" + bashHistorySourceCommand(), named: ".bash_profile", in: home)
            return nil
        }
    }

    private func write(_ text: String, named name: String, in directory: URL) throws {
        try (text + "\n").write(
            to: directory.appending(path: name), atomically: true, encoding: .utf8)
    }
}

private func bashHistorySourceCommand() throws -> String {
    let resource = try #require(
        Bundle.main.path(forResource: "history", ofType: "bash", inDirectory: "ShellIntegration"))
    let path = try #require(TerminalFileDrop.pasteText(for: [resource]))
    return #"builtin source \#(path)"#
}
