// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

/// Keep the expected bindings independent of the app's menu definitions.
struct MenuShortcut {
    let text: String
    let code: UInt16
    let modifiers: NSEvent.ModifierFlags

    private init(_ text: String, _ code: Int, _ modifiers: NSEvent.ModifierFlags = .command) {
        self.text = text
        self.code = UInt16(code)
        self.modifiers = modifiers
    }

    static let newTab = Self("t", kVK_ANSI_T)
    static let newWindow = Self("n", kVK_ANSI_N)
    static let close = Self("w", kVK_ANSI_W)
    static let find = Self("f", kVK_ANSI_F)
    static let splitRight = Self("d", kVK_ANSI_D)
    static let splitBelow = Self("D", kVK_ANSI_D, [.command, .shift])
    static let focusOtherPane = Self("O", kVK_ANSI_O, [.command, .shift])
    static let jumpToAgent = Self("U", kVK_ANSI_U, [.command, .shift])
    static let ask = Self("A", kVK_ANSI_A, [.command, .shift])
    static let followReference = Self("R", kVK_ANSI_R, [.command, .shift])
}

struct ViewKey {
    let text: String
    let code: UInt16

    private init(_ text: String, _ code: Int) {
        self.text = text
        self.code = UInt16(code)
    }

    static let enter = Self("\r", kVK_Return)
    static let escape = Self("\u{1b}", kVK_Escape)
    static let tab = Self("\t", kVK_Tab)
    static let x = Self("x", kVK_ANSI_X)
    static let y = Self("y", kVK_ANSI_Y)
    static let z = Self("z", kVK_ANSI_Z)
    static let o = Self("o", kVK_ANSI_O)
    static let k = Self("k", kVK_ANSI_K)
    static let q = Self("q", kVK_ANSI_Q)
}

extension AppFixture {
    func press(_ shortcut: MenuShortcut, in window: NSWindow) throws {
        try press(shortcut.text, keyCode: shortcut.code, in: window, modifiers: shortcut.modifiers)
    }

    func open(
        _ shortcut: MenuShortcut, in window: NSWindow, expecting count: Int? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> TerminalWindowController {
        let expected = count ?? (delegate.controllers.count + 1)
        try press(shortcut, in: window)
        try #require(delegate.controllers.count == expected, sourceLocation: sourceLocation)
        return try #require(delegate.controllers.last, sourceLocation: sourceLocation)
    }

    /// Resolve the destination and verify its focus separately for every key down.
    func type(_ keys: ViewKey..., in view: @autoclosure () -> NSView) throws {
        for key in keys { try type(key.text, keyCode: key.code, in: view()) }
    }
}

extension TerminalApplicationDelegate {
    /// Pin command routing to this window, independent of AppKit activation.
    func selectWindow(_ window: NSWindow?) {
        windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: window.map { [$0] } ?? [])
        }
    }
}

@MainActor
func activateTestWindow(_ window: NSWindow) async throws {
    // A background Xcode test host drops clicks and may fail to resolve menu targets.
    if !NSApp.isActive {
        try #require(ProcessInfo.processInfo.environment["MOON_RABBIT_TEST_HOST"] == "1")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.promptsUserIfNeeded = false
        configuration.environment = ["MOON_RABBIT_TEST_HOST": "1"]
        let host = try await NSWorkspace.shared.openApplication(
            at: Bundle.main.bundleURL, configuration: configuration)
        try #require(host.processIdentifier == ProcessInfo.processInfo.processIdentifier)
    }
    window.makeKeyAndOrderFront(nil)
    do {
        try await eventually(NSApp.isActive && NSApp.keyWindow === window)
    } catch {
        print("Test host active: \(NSApp.isActive), window key: \(window.isKeyWindow)")
        throw error
    }
}
