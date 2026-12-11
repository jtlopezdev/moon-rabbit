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
        TerminalThemePreference.migrateLegacySelection(in: .standard, from: "local.moonrabbit.app")
        let delegate = TerminalApplicationDelegate(launchPlan: startupLaunchPlan()) {
            SwiftTermSession(frame: $0)
        }
        delegate.updater = TerminalUpdater(
            feedURL: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
        let notificationCenter = TerminalNotificationCenter()
        delegate.installNotifications(using: notificationCenter)
        delegate.installSecureKeyboard(using: TerminalSecureKeyboard.applySystem)
        notificationCenter.registerForSystemResponses()
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
