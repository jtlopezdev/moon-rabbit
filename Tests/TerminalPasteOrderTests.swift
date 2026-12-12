import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func repeatedNativePastesPrecedeImmediateReturns(bracketed: Bool) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let text = bracketed ? "one\ntwo" : "one"
        try #require(board.setString(text, forType: .string))
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home, bracketed: bracketed)) { frame in
            SwiftTermSession(frame: frame, clipboardPasteboard: board)
        }
        defer { app.close() }
        let terminal = try await readyInputReader(in: app)
        let window = try #require(terminal.window)
        try #require(terminal.terminalInputStateSnapshot()?.bracketedPasteMode == bracketed)
        let sends = terminal.process.sendCount
        try pasteThroughMenu(in: window, app: app)
        try pasteThroughMenu(in: window, app: app)
        try app.type("\r", keyCode: 36, in: terminal)
        try app.type("\r", keyCode: 36, in: terminal)
        #expect(terminal.process.sendCount == sends + 4)
        let paste = bracketed ? "\u{1b}[200~one\ntwo\u{1b}[201~" : "one"
        let expected = Data((paste + paste + "\r\r").utf8)
        try await verifyPastedBytes(expected, at: home.appending(path: "bytes"))
        #expect(terminal.process.sendCount == sends + 4)
    }

    @Test
    func droppedPathPrecedesImmediateReturn() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.writeObjects([URL(fileURLWithPath: "/bin/ls") as NSURL]))
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home))
        defer { app.close() }
        let terminal = try await readyInputReader(in: app)
        let sends = terminal.process.sendCount
        try #require(terminal.performDragOperation(FileDropDraggingInfo(board)))
        try app.type("\r", keyCode: 36, in: terminal)
        #expect(terminal.process.sendCount == sends + 2)
        try await verifyPastedBytes(Data("'/bin/ls'\r".utf8), at: home.appending(path: "bytes"))
        #expect(terminal.process.sendCount == sends + 2)
    }

    @Test
    func approvedPastePrecedesReturnInTheApprovalCallback() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.setString("one\rtwo", forType: .string))
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home)) { frame in
            SwiftTermSession(
                frame: frame, clipboardPasteboard: board, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let terminal = try await readyInputReader(in: app)
        let window = try #require(terminal.window)
        let sends = terminal.process.sendCount
        try sendReturnOnApproval(in: terminal, app: app)
        try pasteThroughMenu(in: window, app: app)
        let sheet = try #require(window.attachedSheet)
        let content = try #require(sheet.contentView)
        let button = try #require(alertButton("Paste", in: content))
        #expect(terminal.process.sendCount == sends)
        button.performClick(nil)
        try await verifyPastedBytes(Data("one\rtwo\r".utf8), at: home.appending(path: "bytes"))
        #expect(terminal.process.sendCount == sends + 2)
    }

    private func sendReturnOnApproval(in terminal: TerminalView, app: AppFixture) throws {
        let window = try #require(terminal.window)
        let event = try app.keyEvent("\r", keyCode: 36, in: window, modifiers: [])
        let host = try #require(terminal.textPasteApproval)
        terminal.textPasteApproval = (
            requirements: host.requirements,
            confirm: { [weak window] text, reply in
                host.confirm(text) { approved in
                    #expect(approved)
                    reply(approved)
                    // A later turn could let a queued paste overtake this key.
                    window?.sendEvent(event)
                }
            }
        )
    }
}
