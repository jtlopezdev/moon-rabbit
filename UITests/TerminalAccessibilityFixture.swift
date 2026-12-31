// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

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
    func privatePasteboard(
        containing text: String? = nil, file: StaticString = #filePath, line: UInt = #line
    ) -> NSPasteboard {
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        if let text {
            XCTAssertTrue(board.setString(text, forType: .string), file: file, line: line)
        }
        return board
    }

    func temporaryFolder(named name: String = UUID().uuidString) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func auditSheet(
        _ sheet: XCUIElement, in app: XCUIApplication,
        verifying labels: SheetLabels = SheetLabels(),
        wrappingFolder folder: String? = nil
    ) throws {
        let sheetFrame = sheet.frame
        XCTAssertFalse(sheetFrame.isEmpty)
        let window = app.windows.firstMatch
        let title = window.title
        let titles = window.staticTexts.matching(NSPredicate(format: "value == %@", title))
        let titleFrame = titles.count == 1 ? titles.element.frame : CGRect.null
        let checks: XCUIAccessibilityAuditType = [
            .action, .contrast, .elementDetection, .hitRegion,
        ]
        try app.performAccessibilityAudit(for: checks) { issue in
            guard issue.auditType == .contrast, let element = issue.element,
                element.exists, element.elementType == .staticText
            else { return false }
            // AppKit dims the inactive window title behind the sheet. Each caller
            // audits the complete active window again after dismissing the sheet.
            if !titleFrame.isEmpty, !titleFrame.intersects(sheetFrame), element.frame == titleFrame,
                element.value as? String == title
            {
                print(
                    "Inactive window title reported during sheet audit: \(issue.compactDescription)"
                )
                return true
            }
            return self.verifiedSheetText(
                element, in: sheet, app: app, labels: labels, folder: folder)
        }
    }

    func narrowWindow(_ window: XCUIElement) {
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.998, dy: 0.5))
        let target = window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        edge.click(forDuration: 0.1, thenDragTo: target)
        XCTAssertLessThanOrEqual(window.frame.width, 270)
    }

    private func fixtureApplication(clipboard: NSPasteboard?) throws -> XCUIApplication {
        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let fixtureURL = products.appendingPathComponent("Moon Rabbit Accessibility.app")
        let fixture = try XCTUnwrap(
            Bundle(url: fixtureURL), "Build the MoonRabbitAccessibility scheme.")
        XCTAssertEqual(fixture.bundleIdentifier, "local.moonrabbit.accessibility")
        let app = XCUIApplication(url: fixtureURL)
        let suite = UUID().uuidString
        app.launchEnvironment["MOON_RABBIT_AUDIT_COPY_ACTIVITY"] = suite
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        app.launchEnvironment["MOON_RABBIT_AUDIT_CLIPBOARD"] =
            clipboard?.name.rawValue ?? privatePasteboard().name.rawValue
        app.launchEnvironment["MOON_RABBIT_AUDIT_FIND"] = privatePasteboard().name.rawValue
        addTeardownBlock { @MainActor in app.terminate() }
        return app
    }

    func launchFixture(
        _ mode: TerminalFixtureMode = .terminal, script: String? = nil,
        clipboard: NSPasteboard? = nil, existingExport: URL? = nil, codexFolder: URL? = nil
    ) throws
        -> XCUIApplication
    {
        continueAfterFailure = false
        let app = try fixtureApplication(clipboard: clipboard)
        app.launchArguments = [
            "-terminalWorkspace", "", "-terminalWorkspace.recovery.v2", "",
            "-terminalTheme", "moonRabbit", "-ApplePersistenceIgnoreState", "YES",
        ]
        if mode == .picker { app.launchEnvironment["MOON_RABBIT_AUDIT_PANE_PICKER"] = "1" }
        app.launchEnvironment["MOON_RABBIT_ACCESSIBILITY_SCRIPT"] = script
        app.launchEnvironment["MOON_RABBIT_AUDIT_CODEX_FOLDER"] = codexFolder?.path
        app.launchEnvironment["MOON_RABBIT_AUDIT_EXISTING_EXPORT"] = existingExport?.path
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

extension TerminalAccessibilityAuditTests {
    func launchBlockedTerminal() throws -> XCUIApplication {
        try launchFixture().type("blocked\n").output("input requested")
    }

    func verifyCheckedLineContrast(in app: XCUIApplication) throws {
        let label = app.staticTexts["Showing line 2"]
        XCTAssertEqual(label.value as? String, "Line 2")
        guard app.state == .runningForeground else { return XCTFail("Check lost focus") }
        let screenshot = label.screenshot()
        XCTAssertEqual(app.state, .runningForeground)
        let image = try XCTUnwrap(NSBitmapImageRep(data: screenshot.pngRepresentation)?.cgImage)
        let sample = try XCTUnwrap(SheetTextContrast(image, text: "Line 2"))
        recordContrast(sample, in: screenshot, label: "Checked line")
        print("Checked line measured \(sample.minimumRatio):1")
        XCTAssertTrue(sample.passes)
    }

    private func recordContrast(
        _ sample: SheetTextContrast, in screenshot: XCUIScreenshot, label: String
    ) {
        let evidence = XCTAttachment(screenshot: screenshot)
        evidence.name = String(format: "\(label) contrast %.2f to 1.png", sample.minimumRatio)
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    private func verifiedSheetText(
        _ element: XCUIElement, in sheet: XCUIElement, app: XCUIApplication, labels: SheetLabels,
        folder: String?
    ) -> Bool {
        // Require the same unique label in this sheet before sampling its pixels.
        guard let text = element.value as? String,
            let layout = labels.layout(
                for: text, on: ProcessInfo.processInfo.operatingSystemVersion),
            !element.frame.isEmpty, sheet.frame.contains(element.frame)
        else { return false }
        let matches = sheet.staticTexts.matching(NSPredicate(format: "value == %@", text))
        guard matches.count == 1, matches.element.frame == element.frame else { return false }

        // Element screenshots can capture the window covering the sheet.
        guard app.state == .runningForeground else { return false }
        let screenshot = element.screenshot()
        let rendered = wrappedFolder(in: text, folder: folder, width: element.frame.width)
        guard app.state == .runningForeground,
            let image = NSBitmapImageRep(data: screenshot.pngRepresentation)?.cgImage,
            let contrast = SheetTextContrast(image, text: rendered, layout: layout)
        else { return false }
        recordContrast(contrast, in: screenshot, label: "Sheet label")
        print("Sheet text measured \(contrast.minimumRatio):1 for \(text)")
        return contrast.passes
    }
}
