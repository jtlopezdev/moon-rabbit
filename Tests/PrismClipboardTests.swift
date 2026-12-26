// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    enum PrismRead: CaseIterable {
        case approved, changedBoard, replacedReader, cancelled
    }

    @Test(arguments: PrismRead.allCases)
    func prismAdvancesWhileClipboardConsentIsPending(_ branch: PrismRead) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let session = clipboardSession(board)
        let app = AppFixture(clipboardProbe(branch, in: home)) { _ in session }
        defer { app.close() }
        let window = try #require(session.terminal.window)
        try await prepareClipboardConsent(branch, session: session, in: window, home: home)
        try await answerClipboardPrompt(.read, allow: branch != .cancelled, in: window)
        if branch == .approved {
            try await waitFor("approved reply") { session.terminal.string.contains("read-ok") }
        } else {
            try #require(session.process.sendCount == 1 && session.process.total == 6)
        }
        #expect(session.attentionEpisodes[.resultReady] != nil)
        session.send([106])
        #expect(session.attentionEpisodes[.resultReady] == nil)
        session.send([106])
        try await waitFor("two edits only") { session.terminal.string.contains("edits-ok") }
    }

    private func prepareClipboardConsent(
        _ branch: PrismRead, session: PrismSession, in window: NSWindow, home: URL
    ) async throws {
        try await waitFor("cursor reply behind OSC 52") {
            session.terminal.string.contains("cursor-ok")
        }
        try await waitFor("the original reader’s consent sheet") { window.attachedSheet != nil }
        try #require(session.process.sendCount == 1 && session.process.total == 6)
        let board = session.terminal.clipboard
        try #require(board.string(forType: .string) == "text")
        #expect(session.attentionEpisodes[.resultReady] != nil)
        if branch == .changedBoard {
            board.clearContents()
            try #require(board.setString("text", forType: .string))
        } else if branch == .replacedReader {
            let job = try #require(session.process.foregroundJob())
            let first = try #require(session.targets.snapshot())
            try Data().write(to: home.appending(path: "replace"))
            try await waitFor("exec while consent is pending") {
                session.terminal.string.contains("replacement-ok") && !first.matches(job)
            }
            try #require(session.process.foregroundJob() == job)
        }
    }

    private func clipboardReader(_ branch: PrismRead) -> String {
        let check = #"""
            expected=$(printf '\033]52;p;dGV4dA==\033\\')
            [ "$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)" = "$expected" ] || exit 4
            printf read-ok
            """#
        let edits = #"""
            [ "$(/bin/dd bs=1 count=2 2>/dev/null)" = jj ] || exit 5
            printf edits-ok
            IFS= read -r finish
            """#
        guard branch == .replacedReader else {
            return branch == .approved ? "\(check)\n\(edits)" : edits
        }
        return """
            while [ ! -f replace ]; do /bin/sleep 0.01; done
            exec /bin/sh -c 'printf replacement-ok
            : > replaced
            \(edits)'
            """
    }

    // A cursor reply can reach the child before the main actor sees the
    // request. The file gate orders exec without sending terminal input.
    func clipboardProbe(_ branch: PrismRead, in home: URL) -> ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf '\033]52;c;dGV4dA==\007\033]7501;state=done\007'
            printf '\033]52;p;?\033\\\033[2;3H\033[6n'
            [ "$(/bin/dd bs=1 count=6 2>/dev/null)" = "$(printf '\033[2;3R')" ] || exit 2
            printf cursor-ok
            \#(clipboardReader(branch))
            """#
        ).startingIn(home.path)
    }

    func clipboardSession(_ board: NSPasteboard) -> PrismSession {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        session.terminal.clipboard = board
        session.clipboard = PrismClipboard(session: session, isTargetWindow: { _ in true })
        return session
    }

    @Test(arguments: [false, true])
    func prismPastesMultilineTextBeforeTheNextEdit(bracketed: Bool) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.setString("one\ntwo", forType: .string))
        let session = clipboardSession(board)
        let app = AppFixture(pasteProbe(bracketed)) { _ in session }
        defer { app.close() }
        try await waitFor("paste fixture") { session.terminal.string.contains("paste-ready") }
        let window = try #require(session.terminal.window)
        session.terminal.paste(nil)
        if !bracketed { try await answerClipboardPrompt(.paste, allow: true, in: window) }
        #expect(window.attachedSheet == nil)
        session.send([33])
        try await waitFor("only one paste before !") {
            session.terminal.string.contains("paste-ok")
        }
    }

    private func pasteProbe(_ bracketed: Bool) -> ShellLaunchPlan {
        let mode = bracketed ? #"\033[?2004h"# : ""
        let payload = bracketed ? #"\033[200~one\ntwo\033[201~"# : #"one\rtwo"#
        return shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf '\#(mode)paste-ready'
            expected=$(printf '\#(payload)!')
            [ "$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)" = "$expected" ] || exit 2
            printf paste-ok
            IFS= read -r finish
            """#)
    }

    private var interruptedPasteProbe: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf ready
            IFS= read -r line && [ "$line" = ok ] || exit 2
            printf '\033[?2004lonly-ok'
            IFS= read -r finish
            """#)
    }

    @Test
    func prismRevokesConsentOnModeChangeAndDismissesTheSheetOnClose() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let session = clipboardSession(board)
        let app = AppFixture(interruptedPasteProbe) { _ in session }
        defer { app.close() }
        try await waitFor("reader") { session.terminal.string.contains("ready") }
        let window = try #require(session.terminal.window)
        session.paste("stale\n")
        try #require(window.attachedSheet != nil)
        session.dataReceived(slice: Array("\u{1b}[?2004h".utf8)[...])
        try await waitFor("bracketed mode") { session.bracketedPaste }
        try await answerClipboardPrompt(.paste, allow: true, in: window)
        session.send(Array("ok\r".utf8))
        try await waitFor("no stale paste") { session.terminal.string.contains("only-ok") }
        session.paste("closed\n")
        try #require(window.attachedSheet != nil)
        session.close()
        try await waitFor("sheet dismissal") { window.attachedSheet == nil }
    }

    @Test
    func prismBoundsTheEncodedClipboardFrame() throws {
        let selection = "cp"
        let overhead = "\u{1b}]52;cp;\u{1b}\\".utf8.count
        let capacity = (PrismWriter.byteLimit - overhead) / 4 * 3
        let value = String(repeating: "a", count: capacity)
        let bytes = try #require(PrismClipboard.response(to: selection, with: value))
        #expect(bytes.count <= PrismWriter.byteLimit)
        #expect(PrismClipboard.response(to: selection, with: value + "a") == nil)
    }

    @Test
    func prismRequiresTheActivePaneInTheKeyWindowForProgramWrites() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let app = AppFixture(prismWriteProbe) { _ in clipboardSession(board) }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = try #require(controller.focusedCommandSession as? PrismSession)
        try app.press("d", keyCode: 2, in: window)
        let right = try #require(controller.focusedCommandSession as? PrismSession)
        try #require(left !== right)
        try await requestProgramWrite("active", in: right)
        try #require(board.string(forType: .string) == "active")
        let change = board.changeCount
        try await requestProgramWrite("inactive", in: left)
        #expect(board.changeCount == change)
        right.clipboard = PrismClipboard(session: right, isTargetWindow: { _ in false })
        try await requestProgramWrite("background", in: right)
        #expect(board.changeCount == change)
    }

    private var prismWriteProbe: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf 'write-ready\n'
            while IFS= read -r payload; do
                printf '\033]52;c;%s\007sent:%s\n' "$payload" "$payload"
            done
            """#)
    }

    private func requestProgramWrite(_ text: String, in session: PrismSession) async throws {
        try await waitFor("program writer") { session.terminal.string.contains("write-ready") }
        let payload = Data(text.utf8).base64EncodedString()
        session.send(Array((payload + "\n").utf8))
        try await waitFor("program wrote \(text)") {
            session.terminal.string.contains("sent:\(payload)")
        }
    }
}
