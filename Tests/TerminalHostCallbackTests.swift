// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func clipboardRequestCapturesContextBeforeMainActorDelivery() async throws {
        let session = PrismSession.child()
        try await session.launch(.prompt("ready"), until: "ready", for: "the clipboard reader")
        let trace = ClipboardCallbackTrace()
        let initial = try #require(session.process.foregroundJob())
        let current = Mutex<TerminalForegroundJob?>(initial)
        session.output.start(
            login: nil,
            read: {
                trace.record("prepared")
                return current.withLock { $0 }
            },
            deliver: { record in
                guard case .clipboard("p;?", let origin) = record else {
                    Issue.record("Expected a clipboard query")
                    return
                }
                #expect(origin.job == initial)
                trace.record("delivered")
            })

        session.receive("\u{1b}]52;p;?\u{7}")
        #expect(trace.phases == ["prepared"])
        current.withLock { $0 = nil }
        await drainTerminalCallbacks()
        #expect(trace.phases == ["prepared", "delivered"])
    }

    @Test(arguments: TerminalHostCallback.allCases)
    func hostCallbackStackDepthStaysBounded(callback: TerminalHostCallback) async throws {
        let session = PrismSession.child()
        let count = 128
        let depths = CallbackStackDepths()
        let preparationDepths = CallbackStackDepths()
        try await session.launch(inputScript, until: "fixture-ready", for: "the input reader")
        if callback == .userInput {
            for _ in 1..<count {
                session.afterDraft = { _ in depths.record() }
                try #require(session.send([120]))
            }
            session.afterDraft = { _ in depths.record() }
            try #require(session.send([13]))
            try await session.terminal.expectVisibleLine("fixture-input-received")
        } else {
            callback.install(on: session, recording: depths, preparing: preparationDepths)
            let output = callback.outputEvent
            // As on the serial PTY queue, let the main actor drain a full delivery buffer.
            await Task.detached {
                for _ in 0..<count { session.receive(output) }
            }.value
            try await eventually(depths.count == count)
            try preparationDepths.expectBoundedVariation(4, count: count)
        }
        try depths.expectBoundedVariation(16, count: count)
    }

    @Test(arguments: [false, true])
    func readingClipboardCallbackKeepsStackDepthStable(reinstall: Bool) async throws {
        let session = PrismSession.child()
        try await session.launch(.prompt("ready"), until: "ready", for: "the clipboard reader")
        let count = 128
        let depths = CallbackStackDepths(fromDispatch: true)
        let preparationDepths = CallbackStackDepths(fromDispatch: true)
        let callback = TerminalHostCallback.clipboardRead
        let reads = DispatchQueue(label: "MoonRabbit.tests.clipboard-intake")
        let output = callback.outputEvent
        for index in 0..<count {
            if index == 0 || reinstall {
                callback.install(on: session, recording: depths, preparing: preparationDepths)
            }
            // The first test invocation and resumed tasks have different stack
            // depths. Use one serial producer just like the PTY reader.
            await withCheckedContinuation { continuation in
                reads.async {
                    session.receive(output)
                    continuation.resume()
                }
            }
            // A replacement must not take ownership of the prior delivery.
            await drainTerminalCallbacks()
        }
        try depths.expectBoundedVariation(0, count: count)
        try preparationDepths.expectBoundedVariation(0, count: count)
    }

    private var inputScript: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf 'fixture-ready\n'
            IFS= read -r input || exit 1
            [ "${#input}" = 127 ] || exit 2
            [ -z "${input//x/}" ] || exit 3
            printf 'fixture-input-received\n'
            IFS= read -r finish
            """#)
    }
}

enum TerminalHostCallback: CaseIterable {
    case title, status, userInput, clipboardRead

    @MainActor
    fileprivate func install(
        on session: PrismSession, recording depths: CallbackStackDepths,
        preparing preparationDepths: CallbackStackDepths
    ) {
        let read = session.process.makeForegroundJobReader()
        session.output.start(
            login: nil,
            read: {
                preparationDepths.record()
                return read()
            },
            deliver: { [weak session] record in
                switch (self, record) {
                case (.title, .title), (.status, .status), (.clipboardRead, .clipboard):
                    depths.record()
                default: Issue.record("Unexpected host delivery")
                }
                session?.deliver(record)
            })
    }

    fileprivate var outputEvent: String {
        switch self {
        case .title: "\u{1b}]0;Fixture\u{7}"
        case .status: "\u{1b}]7501;state=blocked:id=fixture\u{7}"
        case .userInput: ""
        case .clipboardRead: "\u{1b}]52;p;?\u{7}"
        }
    }
}

private final class ClipboardCallbackTrace: Sendable {
    private let storage = Mutex<[String]>([])

    var phases: [String] { storage.withLock { $0 } }

    func record(_ phase: String) { storage.withLock { $0.append(phase) } }
}

final class CallbackStackDepths: Sendable {
    private let samples = Mutex<[Int]>([])
    private let fromDispatch: Bool

    init(fromDispatch: Bool = false) { self.fromDispatch = fromDispatch }

    var count: Int { samples.withLock { $0.count } }

    func record() {
        // The main run loop can enter libdispatch at different depths. Compare
        // every frame on the callback side of the queue boundary. A missing
        // boundary is a failed sample, never a reason to skip an observation.
        let depth: Int
        if fromDispatch {
            depth = Thread.callStackSymbols.firstIndex { $0.contains("libdispatch.dylib") } ?? 0
        } else {
            depth = Thread.callStackReturnAddresses.count
        }
        samples.withLock { $0.append(depth) }
    }

    func expectBoundedVariation(
        _ maximum: Int, count: Int, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let depths = samples.withLock { $0 }
        try #require(depths.count == count)
        let shallowest = try #require(depths.min())
        let deepest = try #require(depths.max())
        try #require(shallowest > 0)
        #expect(deepest - shallowest <= maximum, sourceLocation: sourceLocation)
    }
}
