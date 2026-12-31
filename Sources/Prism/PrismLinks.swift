// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import UniformTypeIdentifiers

@MainActor
final class PrismLinks: TerminalLinkPresenter {
    typealias RowClip = (start: Bool, end: Bool)
    private(set) weak var session: PrismSession?
    private let presentAlert: TerminalAlertPresenter
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }

    init(session: PrismSession, present: @escaping TerminalAlertPresenter = presentTerminalAlert) {
        self.session = session
        presentAlert = present
    }

    private func focused(in window: NSWindow) -> Bool {
        guard let session, session.isRunning, session.isActivePane?() != false else { return false }
        return session.terminal.window === window && window.firstResponder === session.terminal
    }

    func present(_ link: PrismLink, at index: Int) {
        guard let window = session?.terminal.window, focused(in: window),
            window.attachedSheet == nil, let target = session?.targets.snapshot()
        else { return }
        if case .visible(let url) = link {
            open(url)
            return
        }
        let url = destination(link)
        presentConsent(confirmation(for: url), in: window, using: presentAlert) {
            [weak self, weak window] response in
            guard let self, let window, let url, response == .alertSecondButtonReturn,
                focused(in: window), session?.targets.snapshot() === target,
                self.link(at: index) == link, destination(link) == url
            else { return }
            open(url)
        }
    }

    private func destination(_ link: PrismLink) -> URL? {
        switch link {
        case .path(let path): resolveLocalFile(path)
        case .visible(let url), .labeled(let url): url
        }
    }

    private func resolveLocalFile(_ path: String) -> URL? {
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
        dismissConsent()
    }
}
