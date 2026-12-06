import Foundation
import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: TerminalHostCallback.allCases)
    func hostCallbackStackDepthStaysBounded(callback: TerminalHostCallback) async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer {
            terminal.terminate()
            _ = terminal.updateUiClosed()
        }
        let count = 128
        let depths = CallbackStackDepths()
        callback.install(on: terminal, recording: depths)
        try await callback.deliver(count, through: terminal)
        await drainTerminalCallbacks()

        // PTY batch boundaries can change the parser's call path by a few frames.
        try depths.expectBoundedVariation(16, count: count)
    }

    @Test(arguments: [false, true])
    func readingClipboardCallbackKeepsStackDepthStable(reinstall: Bool) throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer { _ = terminal.updateUiClosed() }
        let count = 128
        let depths = CallbackStackDepths()
        TerminalHostCallback.clipboardRead.install(on: terminal, recording: depths)

        for _ in 0..<count {
            let callback = terminal.clipboardReadRequestHandler
            if reinstall { terminal.clipboardReadRequestHandler = callback }
            callback?("p") { #expect($0 == nil) }
        }
        try depths.expectBoundedVariation(0, count: count)
    }
}

enum TerminalHostCallback: CaseIterable {
    case title, status, userInput, clipboardRead

    @MainActor
    fileprivate func install(
        on terminal: LocalProcessTerminalView, recording depths: CallbackStackDepths
    ) {
        switch self {
        case .title:
            terminal.setTerminalTitleReceiptHandler { _ in
                depths.record()
                return false
            }
        case .status:
            terminal.setProgramStatusChangeHandler { _ in
                depths.record()
                return false
            }
        case .userInput:
            terminal.setUserInputReceiptHandler {
                depths.record()
                return false
            }
        case .clipboardRead:
            terminal.clipboardReadRequestHandler = { _, reply in
                depths.record()
                reply(nil)
            }
        }
    }

    @MainActor
    fileprivate func deliver(_ count: Int, through terminal: LocalProcessTerminalView) async throws
    {
        let input = String(repeating: "x", count: count - 1)
        let output = String(repeating: outputEvent, count: count)
        terminal.startProcess(
            executable: "/bin/sh", args: ["-c", Self.childScript, "sh", output, input])
        try await waitFor("the child's output to finish parsing") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("fixture-ready")
        }
        guard self == .userInput else { return }
        for key in input.map(String.init) + ["\n"] { terminal.send(txt: key) }
        try await waitFor("the child to receive all identical keystrokes") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains(
                "fixture-input-received")
        }
    }

    private var outputEvent: String {
        switch self {
        case .title: #"\033]0;Fixture\007"#
        case .status: #"\033]7501;state=blocked:id=fixture\007"#
        case .userInput: ""
        case .clipboardRead: #"\033]52;p;?\007"#
        }
    }

    private static let childScript = #"""
        /bin/stty -echo || exit 1
        printf '%bfixture-ready\n' "$1"
        IFS= read -r input || exit 1
        [ "$input" = "$2" ] || exit 2
        printf 'fixture-input-received\n'
        IFS= read -r finish
        """#
}

private final class CallbackStackDepths: Sendable {
    private let samples = Mutex<[Int]>([])

    func record() {
        let depth = Thread.callStackReturnAddresses.count
        samples.withLock { $0.append(depth) }
    }

    func expectBoundedVariation(_ maximum: Int, count: Int) throws {
        let depths = samples.withLock { $0 }
        try #require(depths.count == count)
        let shallowest = try #require(depths.min())
        let deepest = try #require(depths.max())
        try #require(shallowest > 0)
        #expect(deepest - shallowest <= maximum)
    }
}
