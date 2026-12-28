// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import UniformTypeIdentifiers

typealias ScrollbackDestinationReply = @MainActor (URL?) -> Void
typealias ScrollbackDestinationChooser =
    @MainActor (
        NSWindow, URL?, @escaping ScrollbackDestinationReply
    ) -> Void
typealias ScrollbackWriteReply = @MainActor @Sendable (Result<Void, any Error>) -> Void
typealias ScrollbackFileWriter = @MainActor (Data, URL, @escaping ScrollbackWriteReply) -> Void
typealias ScrollbackRecovery =
    @MainActor (any Error, NSWindow?, @escaping @MainActor () -> Void) -> Void

@MainActor
final class TerminalScrollbackExports {
    var writeFile: ScrollbackFileWriter = ScrollbackFiles().write
    var offerRecovery: ScrollbackRecovery = offerScrollbackRecovery
    private var writesInProgress = 0
    private var quitReply: TerminalCloseConfirmation.Reply?
    private(set) var failedWriteCount: UInt64 = 0
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        var chooseDestination = accessibilityScrollbackChooser()
    #else
        var chooseDestination: ScrollbackDestinationChooser = chooseScrollbackExportDestination
    #endif
    var isDeferringQuit: Bool { quitReply != nil }

    func capture(from session: any TerminalSession, in window: NSWindow, log: TerminalRuntimeLog?) {
        let snapshot =
            log?.measure(.exportScrollback) {
                (session.scrollbackExportData(), .captured)
            } ?? session.scrollbackExportData()
        present(snapshot, in: window)
    }

    func present(_ snapshot: Data, in window: NSWindow, retrying previous: URL? = nil) {
        chooseDestination(window, previous) { [self, weak window] destination in
            guard let destination else { return }
            writesInProgress += 1
            writeFile(snapshot, destination) {
                [self, weak window] result in
                finishWrite(result, of: snapshot, to: destination, in: window)
            }
        }
    }

    func deferQuitIfWriting(_ reply: @escaping TerminalCloseConfirmation.Reply) -> Bool {
        guard writesInProgress > 0 else { return false }
        if quitReply == nil { quitReply = reply }
        return true
    }

    private func finishWrite(
        _ result: Result<Void, any Error>, of snapshot: Data, to destination: URL,
        in window: NSWindow?
    ) {
        writesInProgress -= 1
        switch result {
        case .success:
            if writesInProgress == 0 { replyToDeferredQuit(approved: true) }
        case .failure(let error):
            failedWriteCount &+= 1
            replyToDeferredQuit(approved: false)
            offerRecovery(error, window) { [weak self, weak window] in
                guard let window else { return }
                self?.present(snapshot, in: window, retrying: destination)
            }
        }
    }

    private func replyToDeferredQuit(approved: Bool) {
        let reply = quitReply
        quitReply = nil
        reply?(approved)
    }
}

@MainActor
private func offerScrollbackRecovery(
    _ error: any Error, in window: NSWindow?, retry: @escaping @MainActor () -> Void
) {
    let alert = NSAlert()
    alert.messageText = "Couldn’t Export Scrollback"
    alert.informativeText = "\(error.localizedDescription) Try another name or folder."
    guard let window, window.isVisible else {
        alert.addButton(withTitle: "OK")
        alert.present(in: window)
        return
    }
    alert.addButton(withTitle: "Save As…")
    alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1B}"
    alert.beginSheetModal(for: window) { [weak window] response in
        guard response == .alertFirstButtonReturn, window?.isVisible == true else { return }
        retry()
    }
}

@MainActor
func chooseScrollbackExportDestination(
    _ window: NSWindow, previous: URL?, reply: @escaping ScrollbackDestinationReply
) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.plainText]
    panel.nameFieldStringValue = previous?.lastPathComponent ?? "Scrollback.txt"
    if let previous { panel.directoryURL = previous.deletingLastPathComponent() }
    panel.beginSheetModal(for: window) { response in
        reply(response == .OK ? panel.url : nil)
    }
}

private struct ScrollbackFiles {
    private let fileWrites = DispatchQueue(
        label: "MoonRabbit.ScrollbackExports", qos: .userInitiated)

    func write(_ snapshot: Data, to destination: URL, complete: @escaping ScrollbackWriteReply) {
        fileWrites.async {
            let result = Result { try snapshot.write(to: destination, options: .atomic) }
            // AppKit runs the main loop in modal-panel mode while waiting for a quit reply.
            let loop = CFRunLoopGetMain()
            let modes = [RunLoop.Mode.default.rawValue, RunLoop.Mode.modalPanel.rawValue]
            CFRunLoopPerformBlock(loop, modes as CFArray) {
                MainActor.assumeIsolated { complete(result) }
            }
            CFRunLoopWakeUp(loop)
        }
    }
}
