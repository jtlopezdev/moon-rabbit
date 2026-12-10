// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import os

typealias SecureKeyboardDriver = @MainActor (SecureKeyboardAction) -> OSStatus

@MainActor
final class TerminalSecureKeyboard: NSObject, NSMenuItemValidation {
    private let apply: SecureKeyboardDriver
    private let isEligible: @MainActor (TerminalWindow?) -> Bool
    private var requested = false
    // The Carbon calls balance only the acquisition owned by Moon Rabbit.
    private var held = false
    private var releaseRetryPending = false

    init(
        apply: @escaping SecureKeyboardDriver,
        isEligible: @escaping @MainActor (TerminalWindow?) -> Bool
    ) {
        self.apply = apply
        self.isEligible = isEligible
    }

    static func applySystem(_ action: SecureKeyboardAction) -> OSStatus {
        action == .enable ? EnableSecureEventInput() : DisableSecureEventInput()
    }

    func makeMenuItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: "Secure Keyboard Entry", action: #selector(toggle(_:)), keyEquivalent: "")
        item.target = self
        return item
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.state = menuState
        return true
    }

    @objc private func toggle(_ item: NSMenuItem) {
        requested = keyboardState.requestedAfterToggle
        refresh()
        item.state = menuState
    }

    private var keyboardState: SecureKeyboardState {
        SecureKeyboardState(requested: requested, held: held)
    }

    private var menuState: NSControl.StateValue {
        switch keyboardState {
        case .off: .off
        case .on: .on
        case .pending: .mixed
        }
    }

    func refresh(excluding window: TerminalWindow? = nil) {
        guard requested || held else { return }
        reconcile(eligible: isEligible(window))
    }

    func suspend() {
        reconcile(eligible: false)
    }

    func stop() {
        requested = false
        suspend()
    }

    private func reconcile(eligible: Bool, allowReleaseRetry: Bool = true) {
        guard
            let action = SecureKeyboardAction.reconcile(
                requested: requested, eligible: eligible, held: held)
        else { return }
        let status = apply(action)
        guard status == 0 else {
            Logger(
                subsystem: Bundle.main.bundleIdentifier ?? "MoonRabbit", category: "SecureKeyboard"
            )
            .error(
                "Secure Keyboard Entry \(String(describing: action), privacy: .public) failed (\(status))"
            )
            if action == .disable && allowReleaseRetry { scheduleReleaseRetry() }
            return
        }
        held = action == .enable
    }

    private func scheduleReleaseRetry() {
        guard !releaseRetryPending else { return }
        releaseRetryPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            releaseRetryPending = false
            guard held else { return }
            // AppKit may have moved keyboard focus again by the next run-loop turn.
            reconcile(eligible: isEligible(nil), allowReleaseRetry: false)
        }
    }
}

extension TerminalApplicationDelegate {
    func hasTerminalKeyboardFocus(excluding window: TerminalWindow?) -> Bool {
        guard terminalAttention.isApplicationActive(),
            let key = terminalAttention.keyWindow() as? TerminalWindow, key !== window
        else { return false }
        return controllers.contains { $0.window === key && $0.hasTerminalKeyboardFocus }
    }
}
