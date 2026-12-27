// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func pairingUsesAFixedExecutableAndPreservesLiteralFolderArguments() throws {
        let home = "/private/tmp/Moon Rabbit 'test' $project"
        var paths = [String]()
        let missing = CodexInstallation.locate(home: home) {
            paths.append($0)
            return false
        }
        #expect(missing == nil)
        let first = home + "/.local/bin/codex"
        #expect(paths == [first, "/opt/homebrew/bin/codex", "/usr/local/bin/codex"])
        let cli = try #require(CodexInstallation.locate(home: home) { _ in true })
        #expect(cli.executable.path == first)
        #expect(cli.environment["HOME"] == home)
        #expect(Set(cli.environment.keys) == ["HOME", "LANG", "PATH", "TMPDIR", "USER"])
        let endpoint = CodexEndpoint(path: "/private/tmp/peer/socket", server: 1)
        let plan = cli.client(directory: home, server: endpoint)
        let args = plan.arguments
        #expect(plan.directory == home && plan.environment == cli.environment)
        #expect(!args[1].contains(home) && args[3] == first && args.last == home)
        #expect(args.contains("unix://" + endpoint.path))
        #expect(args.contains(#"sandbox_mode="read-only""#))
        let process = cli.server(directory: home, temporary: URL(fileURLWithPath: home))
        #expect(process.executable == first && process.directory == home)
        #expect(process.arguments.contains("--no-daemon"))
        #expect(process.arguments.contains("unix://\(home)/server.sock"))
        #expect(process.environment == cli.environment)
    }

    @Test
    func wrongPeersAndBadOrOversizedRepliesNeverExposeARecord() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let review = try #require(pair.target?.codexClient)
        let endpoint = review.history.endpoint
        let wrong = CodexEndpoint(path: endpoint.path, server: getpid())
        let long = CodexEndpoint(path: String(repeating: "x", count: 104), server: getpid())
        let prior = pair.trace
        for peer in [wrong, long] {
            await #expect(throws: EvidenceIssue.unavailable) {
                try await peer.read { try $0.loaded() }
            }
        }
        try await pair.rejectFrame("8180", as: .unavailable)
        try await pair.rejectFrame("0180", as: .unavailable)
        try await pair.rejectFrame("817e2001", as: .limit)
        try await pair.rejectFrame("817f0000000000010001", as: .limit)
        try await pair.rejectFrame("81087b226964223a327d", as: .mismatch)
        #expect(prior == pair.trace && pair.requests.isEmpty)
        let loaded = try await endpoint.read { try $0.loaded() }
        #expect(loaded == ["thread"])
        try await pair.verifyInput()
    }

    @Test
    func newTerminalChildrenCannotInheritAnOpenCheckConnection() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let endpoint = try #require(pair.target?.codexClient?.history.endpoint)
        let socket = try endpoint.prepareSocket()
        defer { try? socket.close() }
        try endpoint.connect(socket)
        let fd = socket.fileDescriptor
        let flags = fcntl(fd, F_GETFD, 0)
        try #require(flags >= 0)
        #expect(flags & FD_CLOEXEC == FD_CLOEXEC)
        try await verifyChildHasNoSocket(fd, in: pair.home)
        try await pair.verifyInput()
    }

    private func verifyChildHasNoSocket(_ fd: Int32, in home: URL) async throws {
        let child = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { child.close() }
        let check = """
            import os, stat
            try: inherited = stat.S_ISSOCK(os.fstat(\(fd)).st_mode)
            except OSError: inherited = False
            print('check inherited' if inherited else 'check private', flush=True)
            """
        child.launch(
            ShellLaunchPlan(
                executable: "/usr/bin/python3", arguments: ["-I", "-c", check],
                argumentZero: "python3", directory: home.path))
        try await waitFor("the child to check its descriptors") {
            child.terminal.string.contains("check ")
        }
        #expect(child.terminal.string.contains("check private"))
    }

    @Test
    func aVanishedCodexDirectoryRetiresThePrivateServer() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        let cli = try #require(pair.app.delegate.codexInstallation())
        let server = try CodexServer(cli, directory: pair.home.appending(path: "missing").path)
        let folder = URL(fileURLWithPath: server.endpoint.path).deletingLastPathComponent()
        try await waitFor("asynchronous launch failure") { server.reaped() }
        #expect(!server.running && !FileManager.default.fileExists(atPath: folder.path))
        #expect(pair.trace.isEmpty && pair.human.process.sendCount == 0)
    }

    @Test
    func closingTheLastOwnerReapsACodexServerThatIgnoresTermination() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try Data().write(to: pair.home.appending(path: "ignore-stop"))
        let cli = try #require(pair.app.delegate.codexInstallation())
        let reaped: TerminalChildReaped
        let folder: URL
        do {
            let server = try CodexServer(cli, directory: pair.home.path)
            try await server.waitUntilReady()
            folder = try pair.checkIsolatedServer(server)
            reaped = server.reaped
            try #require(server.running && !reaped())
        }
        try await waitFor("escalated peer shutdown after releasing the server") { reaped() }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(!pair.human.terminal.string.contains("private server output"))
        #expect(pair.fixture.board.changeCount == pair.initialChanges)
        #expect(pair.human.process.sendCount == 0 && pair.requests.isEmpty)
    }

    @Test
    func aFailedLaunchOrANonemptyPrivateServerCannotBePaired() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        let absent = CodexInstallation(
            executable: pair.home.appending(path: "absent"), environment: [:])
        #expect(throws: (any Error).self) {
            try CodexServer(absent, directory: pair.home.path)
        }
        let cli = try #require(pair.app.delegate.codexInstallation())
        let server = try CodexServer(cli, directory: pair.home.path)
        defer { server.stop() }
        try await server.waitUntilReady()
        try Data().write(to: pair.home.appending(path: "other"))
        await #expect(throws: EvidenceIssue.changed) { try await server.waitUntilReady() }
        await #expect(throws: EvidenceIssue.changed) { try await server.pinFreshThread() }
        server.stop()
        await #expect(throws: EvidenceIssue.unavailable) { try await server.waitUntilReady() }
        try await waitFor("the test peer to exit") { server.reaped() }
        #expect(pair.target == nil && pair.requests.isEmpty)
        #expect(pair.human.process.sendCount == 0)
    }
}

extension CodexPairFixture {
    func rejectFrame(_ frame: String, as issue: EvidenceIssue) async throws {
        let endpoint = try #require(target?.codexClient?.history.endpoint)
        let wire = home.appending(path: "wire")
        try frame.write(to: wire, atomically: true, encoding: .utf8)
        await #expect(throws: issue) {
            try await endpoint.read { try $0.loaded() }
        }
        try FileManager.default.removeItem(at: wire)
    }
}
