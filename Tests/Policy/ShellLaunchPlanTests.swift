// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct ShellLaunchPlanTests {
    @Test(arguments: [
        ("/opt/homebrew/bin/fish" as String?, "/opt/homebrew/bin/fish", "-fish"),
        (nil, "/bin/zsh", "-zsh"), ("", "/bin/zsh", "-zsh"),
        ("fish", "/bin/zsh", "-zsh"), ("/", "/bin/zsh", "-zsh"),
    ])
    func usesTheAccountsAbsoluteShellOrZshForLogin(
        shell: String?, executable: String, argumentZero: String
    ) {
        let plan = ShellLaunchPlan.login(shell: shell, homeDirectory: "/home")
        #expect(plan.executable == executable)
        #expect(plan.environment == ["SHELL": executable])
        #expect(plan.arguments.isEmpty)
        #expect(plan.argumentZero == argumentZero)
        #expect(plan.directory == "/home")
    }

    @Test(arguments: [("/bin/zsh", "zsh"), ("utility", "utility"), ("/", "Shell"), ("", "Shell")])
    func usesTheExecutableBasenameAsTheShellTitle(executable: String, expected: String) {
        let plan = ShellLaunchPlan(
            executable: executable, arguments: [], argumentZero: "fixture", directory: "/home")
        #expect(plan.shellName == expected)
    }

    @Test
    func changesOnlyTheStartingDirectoryWhenAvailable() {
        func shell(in directory: String) -> ShellLaunchPlan {
            ShellLaunchPlan(
                executable: "/bin/sh", arguments: ["-i"], argumentZero: "-sh", directory: directory)
        }
        let plan = shell(in: "/home")
        #expect(plan.environment.isEmpty)
        #expect(plan.startingIn("/tmp/project") == shell(in: "/tmp/project"))
        #expect(plan.startingIn(nil) == plan)
    }

    @Test
    func onlyInheritedFoldersCanFallBackToThePlannedHome() {
        let home = ShellLaunchPlan.login(shell: "/bin/zsh", homeDirectory: "/home")
        let project = home.inheriting("/project")
        #expect(project.directory == "/project")
        #expect(project.environment == home.environment)
        #expect(project.fallbackDirectory == "/home")
        #expect(home.inheriting(nil) == home)
        #expect(home.inheriting("/home") == home)
        #expect(project.startingIn("/explicit").fallbackDirectory == nil)
        let history = ShellHistoryIntegration(zshStartupDirectory: "/bundle")
        #expect(project.enablingHistory(history, zshDirectory: nil).fallbackDirectory == "/home")
    }
}

struct ShellDirectorySampleTests {
    @Test(arguments: [false, true])
    func useTheLaunchPathOnlyUntilTheFirstLiveObservation(observed: Bool) {
        let pending = ShellDirectorySample(launch: "/project", current: nil, hasChild: true)
        let live = ShellDirectorySample(launch: "/project", current: "/next", hasChild: true)
        let ended = ShellDirectorySample(launch: "/home", current: nil, hasChild: false)
        #expect(
            pending.destination(observedLiveDirectory: observed) == (observed ? nil : "/project"))
        #expect(live.destination(observedLiveDirectory: observed) == "/next")
        #expect(ended.destination(observedLiveDirectory: observed) == (observed ? nil : "/home"))
    }
}

struct ShellHistoryIntegrationTests {
    private let integration = ShellHistoryIntegration(zshStartupDirectory: "/bundle/zsh")

    @Test(arguments: [nil, "", "/home/custom profiles"] as [String?])
    func preservesTheOriginalZshDirectory(directory: String?) {
        let environment = integration.environment(for: "-zsh", zshDirectory: directory)
        #expect(environment["ZDOTDIR"] == "/bundle/zsh")
        #expect(environment["MOON_RABBIT_ZDOTDIR"] == directory)
    }

    @Test
    func onlyLoginZshWithTheStartupShimChangesTheEnvironment() {
        for argument in ["-bash", "-fish", "-sh", "-nu", "zsh", ""] {
            #expect(
                integration.environment(for: argument, zshDirectory: "/home").isEmpty, "\(argument)"
            )
        }
        let missing = ShellHistoryIntegration(zshStartupDirectory: nil)
        #expect(missing.environment(for: "-zsh", zshDirectory: "/home").isEmpty)
    }

    @Test
    func newTabsKeepTheLoginShellIntegrationWhenTheyInheritADirectory() {
        let plan = ShellLaunchPlan.login(shell: nil, homeDirectory: "/home")
            .enablingHistory(integration, zshDirectory: nil)
        let tab = plan.startingIn("/project")
        #expect(tab.directory == "/project")
        #expect(tab.environment == ["SHELL": "/bin/zsh", "ZDOTDIR": "/bundle/zsh"])
        #expect(tab.executable == "/bin/zsh" && tab.argumentZero == "-zsh")
    }

    @Test
    func theStartupShimReplacesZshDirectoryOnlyForAnUnconfiguredLogin() {
        func launch(arguments: [String]) -> ShellLaunchPlan {
            ShellLaunchPlan(
                executable: "/bin/zsh", arguments: arguments, argumentZero: "-zsh",
                directory: "/home", environment: ["ZDOTDIR": "/user", "LANG": "C"])
        }
        let command = launch(arguments: ["-f", "-i"])
        #expect(command.enablingHistory(integration, zshDirectory: "/home") == command)
        let integrated = launch(arguments: []).enablingHistory(integration, zshDirectory: "/user")
        #expect(
            integrated.environment == [
                "ZDOTDIR": "/bundle/zsh", "MOON_RABBIT_ZDOTDIR": "/user", "LANG": "C",
            ])
    }
}

struct ShellEnvironmentTests {
    @Test
    func launchOverridesPreserveOtherAccountAgentAndLocaleValues() {
        let parent = [
            "DISPLAY": ":0", "HOME": "/home/test", "LANG": "fr_FR.UTF-8",
            "LC_ALL": "C", "LC_CTYPE": "fr_FR.UTF-8", "LC_NUMERIC": "de_DE.UTF-8",
            "LOGNAME": "login", "SSH_AUTH_SOCK": "/tmp/agent=a b", "USER": "user",
            "TERM": "parent", "COLORTERM": "parent", "SHELL": "/bin/bash", "UNRELATED": "ignored",
        ]
        #expect(
            ShellEnvironment.entries(inheriting: parent) == [
                "COLORTERM=truecolor", "DISPLAY=:0", "HOME=/home/test", "LANG=fr_FR.UTF-8",
                "LC_ALL=C", "LC_CTYPE=fr_FR.UTF-8", "LC_NUMERIC=de_DE.UTF-8", "LOGNAME=login",
                "SSH_AUTH_SOCK=/tmp/agent=a b", "TERM=xterm-256color", "USER=user",
            ])
        let changes = ["HOME": "/fixture", "ZDOTDIR": "/bundle/zsh"]
        let updated = ShellEnvironment.entries(
            inheriting: ["HOME": "/account", "LANG": "C"], overriding: changes)
        #expect(
            updated == [
                "COLORTERM=truecolor", "HOME=/fixture", "LANG=C", "TERM=xterm-256color",
                "ZDOTDIR=/bundle/zsh",
            ])
    }

    @Test(arguments: [nil, ""] as [String?])
    func usesUTF8FallbackForAnUnspecifiedLanguage(language: String?) {
        var parent = [String: String]()
        parent["LANG"] = language
        #expect(
            ShellEnvironment.entries(inheriting: parent) == [
                "COLORTERM=truecolor", "LANG=en_US.UTF-8", "TERM=xterm-256color",
            ])
    }
}
