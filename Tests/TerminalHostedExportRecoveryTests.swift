// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test(arguments: [false, true])
    func hostedExportFailureKeepsItsWindowAndRevision(failureFirst: Bool) async throws {
        let first = try HostedTerminal(setup: HostedExports.setup)
        defer { first.close() }
        let probe = try HostedExports(first)
        defer { probe.close() }
        let alpha = try await probe.captureThenAdvance(first, "alpha")
        let second = try HostedTerminal(setup: HostedExports.setup, sharing: first.application)
        defer { second.close() }
        let bravo = try await probe.captureThenAdvance(second, "bravo")
        try probe.watch(second, pane: second.left, also: first)
        let missing = probe.directory.appending(path: "missing/alpha.txt")
        let valid = probe.directory.appending(path: "bravo.txt")
        try await probe.choose(0, missing)
        try probe.expectFiles([:])
        try await probe.choose(1, valid)
        try probe.expectFiles([valid: bravo])
        try probe.finishFailure(failureFirst, owner: first.window)
        try probe.expectFiles([valid: bravo])
        try await probe.retry(
            missing, in: first.window, expected: alpha, keeping: [valid: bravo])
        try first.host.checkIsolation()
    }

    @Test
    func hostedExportTwoFailuresKeepSeparateRetrySnapshots() async throws {
        let first = try HostedTerminal(setup: HostedExports.setup)
        defer { first.close() }
        let probe = try HostedExports(first)
        defer { probe.close() }
        let alpha = try await probe.captureThenAdvance(first, "alpha")
        let second = try HostedTerminal(setup: HostedExports.setup, sharing: first.application)
        defer { second.close() }
        let bravo = try await probe.captureThenAdvance(second, "bravo")
        try probe.watch(second, pane: second.left, also: first)
        let alphaPath = probe.directory.appending(path: "missing/alpha.txt")
        let bravoPath = probe.directory.appending(path: "other/bravo.txt")
        try await probe.choose(0, alphaPath)
        try await probe.choose(1, bravoPath)
        try probe.failBoth(first: first.window, second: second.window)
        try probe.offerRetry(0, in: second.window, previous: bravoPath)
        try probe.offerRetry(1, in: first.window, previous: alphaPath)
        let savedA = probe.directory.appending(path: "alpha.txt")
        let savedB = probe.directory.appending(path: "bravo.txt")
        try await probe.choose(3, savedA)
        try probe.expectFiles([savedA: alpha])
        try await probe.choose(2, savedB)
        try probe.finishPair(in: (3, 2), files: [savedA: alpha, savedB: bravo], failures: 2)
    }
}

extension HostedExports {
    fileprivate func failBoth(first: NSWindow, second: NSWindow) throws {
        try expectFiles([:])
        try finish(1)
        try #require(recoveries.requests == [ObjectIdentifier(second)])
        try finish(0)
        try #require(recoveries.requests == [ObjectIdentifier(second), ObjectIdentifier(first)])
        try #require(exports.failedWriteCount == 2)
        expectNoWrite()
        try expectFiles([:])
    }

    fileprivate func offerRetry(_ index: Int, in owner: NSWindow, previous: URL) throws {
        try #require(recoveries.pendingIndices.contains(index))
        try #require(recoveries.requests[index] == ObjectIdentifier(owner))
        let before = choices.requests
        try recoveries.respond(to: index, with: true)
        try verifyFocus()
        try #require(choices.requests == before + [Choice(owner, previous: previous)])
    }

    fileprivate func finishFailure(_ failureFirst: Bool, owner: NSWindow) throws {
        try deferQuit()
        if !failureFirst {
            try finish(1)
            #expect(quitReplies.isEmpty)
            #expect(exports.isDeferringQuit)
            #expect(recoveries.requests.isEmpty)
        }
        try finish(0)
        try #require(quitReplies == [false])
        try #require(recoveries.requests == [ObjectIdentifier(owner)])
        try #require(exports.failedWriteCount == 1)
        try #require(!exports.isDeferringQuit)
        try #require(writes.pendingIndices == (failureFirst ? [1] : []))
    }

    fileprivate func retry(
        _ previous: URL, in owner: NSWindow, expected: Data, keeping files: [URL: Data]
    ) async throws {
        try offerRetry(0, in: owner, previous: previous)
        try #require(choices.pendingIndices == [2])
        try expectFiles(files)
        let retry = directory.appending(path: "saved.txt")
        try await choose(2, retry)
        var saved = files
        saved[retry] = expected
        try expectFiles(saved)
        try deferQuit()
        try finish(2)
        if writes.pendingIndices == [1] {
            #expect(quitReplies == [false])
            #expect(exports.isDeferringQuit)
            try expectFiles(saved)
            try finish(1)
        }
        #expect(quitReplies == [false, true])
        try expectFiles(saved)
        expectIdle(failures: 1)
    }
}
