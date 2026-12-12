// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

func startupLaunchPlan() -> ShellLaunchPlan {
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        if let script = ProcessInfo.processInfo.environment["MOON_RABBIT_ACCESSIBILITY_SCRIPT"] {
            return ShellLaunchPlan(
                executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
                directory: FileManager.default.temporaryDirectory.path)
        }
    #endif
    return LoginAccount.launchPlan()
}

#if MOON_RABBIT_ACCESSIBILITY_TESTS
    import AppKit

    @MainActor
    final class TerminalPanePickerAuditFixture: NSObject, NSApplicationDelegate {
        private let picker = TerminalPanePicker { _ in false }

        static func runIfRequested(in application: NSApplication) -> Bool {
            guard ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_PANE_PICKER"] == "1" else {
                return false
            }
            let fixture = Self()
            application.delegate = fixture
            withExtendedLifetime(fixture) { application.run() }
            return true
        }

        func applicationDidFinishLaunching(_ notification: Notification) {
            NSApplication.shared.activate()
            let panes = [
                TerminalPaneChoice(
                    id: UUID(), title: "Agent review", folder: "~/worktrees/review/moon-rabbit",
                    position: "Left pane", status: .needsInput, canReveal: true),
                TerminalPaneChoice(
                    id: UUID(), title: "Agent review", folder: "~/worktrees/changes/moon-rabbit",
                    position: "Right pane", status: .resultReady, canReveal: true),
            ]
            picker.present(panes, from: nil)
            // Keyboard tests cover the field editor. Audit the panel with its editor detached.
            picker.window?.makeFirstResponder(nil)
        }
    }

    @MainActor
    final class MixedFileDragSource: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
        static func install(in content: NSView) {
            guard ProcessInfo.processInfo.environment["MOON_RABBIT_MIXED_DRAG"] == "1" else {
                return
            }
            let source = MixedFileDragSource(frame: NSRect(x: 18, y: 22, width: 80, height: 40))
            source.setAccessibilityElement(true)
            source.setAccessibilityRole(.group)
            source.setAccessibilityLabel("Mixed drag source")
            source.wantsLayer = true
            source.layer?.backgroundColor = NSColor.systemBlue.cgColor
            content.addSubview(source)
        }

        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            let provider = NSFilePromiseProvider(fileType: "public.png", delegate: self)
            let file = URL(fileURLWithPath: "/bin/ls") as NSURL
            let items = [
                NSDraggingItem(pasteboardWriter: provider), NSDraggingItem(pasteboardWriter: file),
            ]
            for item in items {
                item.setDraggingFrame(bounds, contents: NSImage(size: bounds.size))
            }
            beginDraggingSession(with: items, event: event, source: self)
        }

        func draggingSession(
            _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation { .copy }

        nonisolated func filePromiseProvider(
            _ provider: NSFilePromiseProvider, fileNameForType type: String
        ) -> String { "Promised.png" }

        nonisolated func filePromiseProvider(
            _ provider: NSFilePromiseProvider, writePromiseTo url: URL,
            completionHandler: @escaping (Error?) -> Void
        ) {
            do {
                try Data("delivery".utf8).write(to: url)
                completionHandler(nil)
            } catch { completionHandler(error) }
        }
    }
#endif
