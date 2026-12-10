// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import UniformTypeIdentifiers

typealias ScrollbackDestinationReply = @MainActor (URL?) -> Void
typealias ScrollbackDestinationChooser =
    @MainActor (
        NSWindow, @escaping ScrollbackDestinationReply
    ) -> Void

@MainActor
final class TerminalScrollbackExports {
    private let fileWrites = DispatchQueue(
        label: "MoonRabbit.ScrollbackExports", qos: .userInitiated)
    private var writesInProgress = 0
    private var quitReply: TerminalCloseConfirmation.Reply?
    private(set) var failedWriteCount: UInt64 = 0
    var chooseDestination: ScrollbackDestinationChooser = chooseScrollbackExportDestination
    var isDeferringQuit: Bool { quitReply != nil }

    func present(_ snapshot: Data, in window: NSWindow) {
        chooseDestination(window) { [self, weak window] destination in
            guard let destination else { return }
            writesInProgress += 1
            writeScrollbackFile(snapshot, to: destination, on: fileWrites) {
                [self, weak window] result in
                finishWrite(result, in: window)
            }
        }
    }

    func deferQuitIfWriting(_ reply: @escaping TerminalCloseConfirmation.Reply) -> Bool {
        guard writesInProgress > 0 else { return false }
        if quitReply == nil { quitReply = reply }
        return true
    }

    private func finishWrite(_ result: Result<Void, any Error>, in window: NSWindow?) {
        writesInProgress -= 1
        switch result {
        case .success:
            if writesInProgress == 0 { replyToDeferredQuit(approved: true) }
        case .failure(let error):
            failedWriteCount &+= 1
            replyToDeferredQuit(approved: false)
            let alert = NSAlert()
            alert.messageText = "Couldn’t Export Scrollback"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.present(in: window)
        }
    }

    private func replyToDeferredQuit(approved: Bool) {
        let reply = quitReply
        quitReply = nil
        reply?(approved)
    }
}

@MainActor
func chooseScrollbackExportDestination(
    _ window: NSWindow, reply: @escaping ScrollbackDestinationReply
) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.plainText]
    panel.nameFieldStringValue = "Scrollback.txt"
    panel.beginSheetModal(for: window) { response in
        reply(response == .OK ? panel.url : nil)
    }
}

private func writeScrollbackFile(
    _ snapshot: Data, to destination: URL, on fileWrites: DispatchQueue,
    complete: @escaping @MainActor @Sendable (Result<Void, any Error>) -> Void
) {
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
