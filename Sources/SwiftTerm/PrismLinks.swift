// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import UniformTypeIdentifiers

@MainActor
final class PrismLinks: NSObject {
    private weak var session: PrismSession?
    private weak var sheet: NSWindow?
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }

    init(session: PrismSession) { self.session = session }

    // Only consider a visible, explicit path token. Never infer a path from
    // hidden hyperlink metadata or from the app's own current directory.
    static func token(in display: String, at index: Int, joins: [Bool] = []) -> String? {
        guard index >= 0, index < display.utf16.count else { return nil }
        let sample = PrismViewReading(display, joins: joins)
        let position = sample.logical(NSRange(location: index, length: 0)).location
        let text = sample.text as String
        guard position < text.utf16.count else { return nil }
        let cursor = String.Index(utf16Offset: position, in: text)
        guard !text[cursor].isWhitespace else { return nil }
        let start = text[..<cursor].lastIndex(where: \.isWhitespace).map { text.index(after: $0) }
        // A leading slash can be the tail of a web URL whose first row is offscreen.
        if start == nil && joins.first == true { return nil }
        let suffix = text[cursor...].prefix { !$0.isWhitespace }
        let value = String(text[(start ?? text.startIndex)..<suffix.endIndex])
        return value.hasPrefix("./") || value.hasPrefix("../") || value.hasPrefix("/") ? value : nil
    }

    private func focused(in window: NSWindow) -> Bool {
        guard let session, session.isRunning, session.isActivePane?() != false else { return false }
        return session.terminal.window === window && window.firstResponder === session.terminal
    }

    func present(_ path: String) {
        guard let window = session?.terminal.window, focused(in: window),
            window.attachedSheet == nil, let target = session?.targets.snapshot()
        else { return }
        let url = destination(path)
        let alert = confirmation(for: url)
        sheet = alert.window
        alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) {
            [weak self, weak window] response in
            guard let self, let window, let url, response == .alertSecondButtonReturn,
                focused(in: window), session?.targets.snapshot() === target,
                destination(path) == url
            else { return }
            open(url)
        }
    }

    private func confirmation(for url: URL?) -> NSAlert {
        let alert = NSAlert()
        if let url {
            alert.messageText = "Open this local file?"
            alert.informativeText = "Resolved using the shell’s current folder."
            alert.accessoryView = destinationView(url.path)
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
            alert.addButton(withTitle: "Open File").keyEquivalent = ""
        } else {
            alert.messageText = "Relative file unavailable"
            alert.informativeText =
                "Moon Rabbit couldn’t find an openable file in the local shell’s current folder."
            alert.addButton(withTitle: "OK")
        }
        return alert
    }

    private func destination(_ path: String) -> URL? {
        guard let session, session.foregroundActivity() == .shell,
            let directory = session.directorySample().current, directory.hasPrefix("/"),
            Self.printable(path)
        else { return nil }
        let base = URL(fileURLWithPath: directory, isDirectory: true)
        let url = URL(fileURLWithPath: path, relativeTo: base).absoluteURL.resolvingSymlinksInPath()
        guard Self.printable(url.path), Self.canOpen(url) else { return nil }
        return url
    }

    private static func printable(_ text: String) -> Bool {
        !text.unicodeScalars.contains {
            [.control, .format, .lineSeparator, .paragraphSeparator].contains(
                $0.properties.generalCategory)
        }
    }

    private static func canOpen(_ url: URL) -> Bool {
        let blocked: Set<String> = [
            "action", "app", "applescript", "class", "command", "desktop", "inetloc", "jar",
            "mobileconfig", "mpkg", "pkg", "scpt", "terminal", "tool", "url", "webloc", "workflow",
        ]
        guard !blocked.contains(url.pathExtension.lowercased()),
            let info = try? url.resourceValues(forKeys: [
                .contentTypeKey, .isExecutableKey, .isRegularFileKey, .isDirectoryKey,
                .isPackageKey,
            ]), info.isPackage != true, let type = info.contentType,
            ![UTType.application, .executable, .script].contains(where: { type.conforms(to: $0) })
        else { return false }
        return info.isDirectory == true
            || (info.isRegularFile == true && info.isExecutable == false)
    }

    func deactivate() {
        session = nil
        if let sheet { sheet.sheetParent?.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
    }

    private func destinationView(_ path: String) -> NSView {
        let limit = NSSize(width: 280, height: 192)
        let label = TerminalTextLabel.wrapping(path)
        label.lineBreakMode = .byCharWrapping
        label.preferredMaxLayoutWidth = limit.width
        label.setFrameSize(label.intrinsicContentSize)
        guard label.frame.height > limit.height else { return label }

        // Keep the buttons on screen even for paths expanded by escaping control characters.
        let scroll = NSTextView.scrollableTextView()
        scroll.setFrameSize(limit)
        guard let text = scroll.documentView as? NSTextView else { return label }
        text.isEditable = false
        text.isRichText = false
        text.font = label.font
        text.setAccessibilityLabel("File path")
        text.delegate = self
        text.string = path
        return scroll
    }
}

extension PrismLinks: NSTextViewDelegate {
    // The read-only destination otherwise consumes Return as a newline.
    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)),
            let button = textView.window?.defaultButtonCell
        else { return false }
        button.performClick(textView)
        return true
    }
}
