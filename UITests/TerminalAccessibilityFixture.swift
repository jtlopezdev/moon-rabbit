// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

private let accessibilityShellScript = #"""
    printf '\033]0;Accessibility fixture\007fixture ready\nreview target 314159\n'
    while IFS= read -r command; do
        case "$command" in
            scrollback)
                printf 'scrollback target 271828\n'
                for i in {1..100}; do printf 'fixture line %s\n' "$i"; done ;;
            blocked) printf '\033]7501;state=blocked\007\ninput requested\n' ;;
            idle) printf '\033]7501;state=idle\007\ninput acknowledged\n' ;;
            *) printf 'fixture received %s\n' "$command" ;;
        esac
    done
    """#

private let mixedFileDragScript = #"""
    printf '\033]0;Accessibility fixture\007fixture ready\n'
    IFS= read -r command || exit 1
    paths=( "${(@Q)${(z)command}}" )
    if [[ $#paths -eq 2 && -r $paths[1] && -r $paths[2] ]]; then
        printf '\nreceived %s,%s\n' "${paths[1]:t}" "${paths[2]:t}"
    fi
    IFS= read -r finish
    """#

enum TerminalFixtureMode {
    case terminal, picker, mixedDrag
}

extension TerminalAccessibilityAuditTests {
    @MainActor
    func launchFixture(_ mode: TerminalFixtureMode = .terminal) throws -> XCUIApplication {
        continueAfterFailure = false
        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let fixtureURL = products.appendingPathComponent("Moon Rabbit Accessibility.app")
        let fixture = try XCTUnwrap(
            Bundle(url: fixtureURL), "Build the MoonRabbitAccessibility scheme.")
        XCTAssertEqual(fixture.bundleIdentifier, "local.moonrabbit.accessibility")
        let app = XCUIApplication(url: fixtureURL)
        addTeardownBlock { @MainActor in app.terminate() }
        app.launchArguments = [
            "-terminalWorkspace", "", "-terminalTheme", "moonRabbit",
            "-ApplePersistenceIgnoreState", "YES",
        ]
        app.launchEnvironment["MOON_RABBIT_ACCESSIBILITY_SCRIPT"] = accessibilityShellScript
        if mode == .picker { app.launchEnvironment["MOON_RABBIT_AUDIT_PANE_PICKER"] = "1" }
        if mode == .mixedDrag {
            app.launchEnvironment["MOON_RABBIT_MIXED_DRAG"] = "1"
            app.launchEnvironment["MOON_RABBIT_ACCESSIBILITY_SCRIPT"] = mixedFileDragScript
        }
        app.launch()
        if mode != .picker {
            XCTAssertTrue(app.windows["Accessibility fixture"].waitForExistence(timeout: 10))
        }
        return app
    }
}
