// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@main
@MainActor
enum MoonRabbit {
    static func main() {
        let application = NSApplication.shared
        NSWindow.allowsAutomaticWindowTabbing = false
        if ProcessInfo.processInfo.environment["MOON_RABBIT_TEST_HOST"] == "1" {
            application.run()
            return
        }
        #if MOON_RABBIT_ACCESSIBILITY_TESTS
            if TerminalPanePickerAuditFixture.runIfRequested(in: application) { return }
        #endif
        run(application, with: startupDelegate(), eventLoop: application.run)
    }

    static func run(
        _ application: NSApplication, with delegate: TerminalApplicationDelegate,
        eventLoop: () -> Void
    ) {
        let notificationCenter = TerminalNotificationCenter()
        delegate.installNotifications(using: notificationCenter)
        delegate.installSecureKeyboard(using: TerminalSecureKeyboard.applySystem)
        notificationCenter.registerForSystemResponses()
        application.delegate = delegate
        withExtendedLifetime(delegate, eventLoop)
    }
}

extension MoonRabbit {
    #if MOON_RABBIT_EXPERIMENTAL
        static let displayName = "Experimental Moon Rabbit"
    #else
        static let displayName = "Moon Rabbit"
    #endif

    static func startupDelegate(
        defaults: UserDefaults = .standard, legacyDomain: String = "local.moonrabbit.app"
    ) -> TerminalApplicationDelegate {
        #if !MOON_RABBIT_EXPERIMENTAL
            TerminalThemePreference.migrateLegacySelection(in: defaults, from: legacyDomain)
        #endif
        let activity = startupCopyActivity(in: defaults)
        let delegate = TerminalApplicationDelegate(
            launchPlan: startupLaunchPlan(), defaults: defaults
        ) {
            startupSession($0, copyActivity: activity)
        }
        delegate.copyActivity = activity
        #if MOON_RABBIT_ACCESSIBILITY_TESTS
            delegate.codexInstallation = auditCodex
        #endif
        #if !MOON_RABBIT_EXPERIMENTAL
            delegate.updater = TerminalUpdater(
                feedURL: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
        #endif
        return delegate
    }

    private static func startupCopyActivity(in defaults: UserDefaults) -> TerminalCopyActivity? {
        #if MOON_RABBIT_EXPERIMENTAL
            return TerminalCopyActivity(defaults: defaults)
        #elseif MOON_RABBIT_ACCESSIBILITY_TESTS
            guard
                let suite = ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_COPY_ACTIVITY"],
                let id = UUID(uuidString: suite),
                let isolated = UserDefaults(suiteName: id.uuidString)
            else { return nil }
            return TerminalCopyActivity(defaults: isolated, pasteboard: auditClipboard ?? .general)
        #else
            return nil
        #endif
    }
}

#if MOON_RABBIT_ACCESSIBILITY_TESTS
    private var auditFolder: String? {
        ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_CODEX_FOLDER"]
    }

    /// Accessibility fixtures may only pair with their disposable test peer.
    private func auditCodex() -> CodexInstallation? {
        guard let folder = auditFolder else { return nil }
        return CodexInstallation(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-B", "-I", folder + "/peer.py"],
            environment: ["HOME": folder, "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"])
    }

    @MainActor
    var auditClipboard: NSPasteboard? {
        ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_CLIPBOARD"].map {
            NSPasteboard(name: NSPasteboard.Name($0))
        }
    }
#endif

func startupLaunchPlan() -> ShellLaunchPlan {
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        let script =
            ProcessInfo.processInfo.environment["MOON_RABBIT_ACCESSIBILITY_SCRIPT"]
            ?? accessibilityShellScript
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
            directory: auditFolder ?? FileManager.default.temporaryDirectory.path)
    #else
        return LoginAccount.launchPlan()
    #endif
}

#if MOON_RABBIT_ACCESSIBILITY_TESTS
    import AppKit

    @MainActor
    func accessibilityScrollbackChooser() -> ScrollbackDestinationChooser {
        guard let path = ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_EXISTING_EXPORT"]
        else { return chooseScrollbackExportDestination }
        let fixture = URL(fileURLWithPath: path)
        return { window, _, reply in
            // Only the fixture can be overwritten. A different destination
            // must also fail the test that approves the replacement.
            chooseScrollbackExportDestination(window, previous: fixture) { destination in
                let selected = destination?.resolvingSymlinksInPath()
                reply(selected == fixture.resolvingSymlinksInPath() ? fixture : nil)
            }
        }
    }

    private let accessibilityShellScript = #"""
        printf '\033]0;Accessibility fixture\007fixture ready\nreview target 314159\n'
        while IFS= read -r command; do
            case "$command" in
                scrollback)
                    printf 'scrollback target 271828\n'
                    for i in {1..100}; do printf 'fixture line %s\n' "$i"; done ;;
                blocked) printf '\033]7501;state=blocked\007\ninput requested\n' ;;
                idle) printf '\033]7501;state=idle\007\ninput acknowledged\n' ;;
                x) printf 'received exactly one x\n' ;;
                *) printf 'fixture received %s\n' "$command" ;;
            esac
        done
        """#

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

        // A single press can generate several mouseDragged events.
        override func mouseDown(with event: NSEvent) {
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
