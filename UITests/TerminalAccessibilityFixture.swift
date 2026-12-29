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
    @MainActor
    func temporaryFolder(named name: String = UUID().uuidString) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    @MainActor
    func openAboutPanel(in app: XCUIApplication) -> XCUIElement {
        let applicationMenu = app.menuBars.menuBarItems.element(boundBy: 1)
        applicationMenu.click()
        applicationMenu.menuItems["About Moon Rabbit"].click()
        let about = app.dialogs.firstMatch
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        about.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).click()
        return about
    }

    @MainActor
    func expectCenteredTitle(_ value: String, in app: XCUIApplication) {
        let window = app.windows.firstMatch
        let titles = window.staticTexts.matching(NSPredicate(format: "value == %@", value))
        XCTAssertTrue(titles.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(window.title, value)
        XCTAssertEqual(titles.count, 1)
        XCTAssertEqual(titles.element.frame.midX, window.frame.midX, accuracy: 1)
    }

    @MainActor
    func auditSheet(
        _ sheet: XCUIElement, in app: XCUIApplication, macOS27: Set<String> = [],
        tahoe: Set<String> = [],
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
        let labels = SheetTextContrast.labels(
            on: ProcessInfo.processInfo.operatingSystemVersion, tahoe: tahoe, macOS27: macOS27)
        try app.performAccessibilityAudit(for: checks) { issue in
            guard issue.auditType == .contrast, let element = issue.element,
                element.exists, element.elementType == .staticText
            else { return false }
            // AppKit dims the inactive window title behind the sheet. Each caller
            // audits the complete active window again after dismissing the sheet.
            if !titleFrame.isEmpty, !titleFrame.intersects(sheetFrame), element.frame == titleFrame,
                element.value as? String == title
            {
                print("Inactive window title reported: \(issue.compactDescription)")
                return true
            }
            return self.verifiedSheetText(
                element, in: sheet, app: app, labels: labels, folder: folder)
        }
    }

    @MainActor
    func narrowWindow(_ window: XCUIElement) {
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.998, dy: 0.5))
        let target = window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        edge.click(forDuration: 0.1, thenDragTo: target)
        XCTAssertLessThanOrEqual(window.frame.width, 270)
    }

    @MainActor
    func splitWindow(_ app: XCUIApplication) {
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(app.textViews.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews.count, 2)
    }

    @MainActor
    func expectTerminalOutput(_ text: String, in app: XCUIApplication) {
        let output = NSPredicate(format: "value CONTAINS %@", text)
        let match = app.textViews.matching(output).firstMatch
        XCTAssertTrue(match.exists || match.waitForExistence(timeout: 5))
    }

    @MainActor
    private func fixtureApplication(clipboardName: String?) throws -> XCUIApplication {
        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let fixtureURL = products.appendingPathComponent("Moon Rabbit Accessibility.app")
        let fixture = try XCTUnwrap(
            Bundle(url: fixtureURL), "Build the MoonRabbitAccessibility scheme.")
        XCTAssertEqual(fixture.bundleIdentifier, "local.moonrabbit.accessibility")
        let app = XCUIApplication(url: fixtureURL)
        let suite = UUID().uuidString
        app.launchEnvironment["MOON_RABBIT_AUDIT_COPY_ACTIVITY"] = suite
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        if let clipboardName {
            app.launchEnvironment["MOON_RABBIT_AUDIT_CLIPBOARD"] = clipboardName
        } else {
            let board = NSPasteboard.withUniqueName()
            app.launchEnvironment["MOON_RABBIT_AUDIT_CLIPBOARD"] = board.name.rawValue
            addTeardownBlock { @MainActor in board.releaseGlobally() }
        }
        let findBoard = NSPasteboard.withUniqueName()
        app.launchEnvironment["MOON_RABBIT_AUDIT_FIND"] = findBoard.name.rawValue
        addTeardownBlock { @MainActor in findBoard.releaseGlobally() }
        addTeardownBlock { @MainActor in app.terminate() }
        return app
    }

    @MainActor
    func launchFixture(
        _ mode: TerminalFixtureMode = .terminal, script: String? = nil,
        clipboardName: String? = nil, existingExport: URL? = nil, codexFolder: URL? = nil
    ) throws
        -> XCUIApplication
    {
        continueAfterFailure = false
        let app = try fixtureApplication(clipboardName: clipboardName)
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
    @MainActor
    func launchBlockedTerminal() throws -> XCUIApplication {
        let app = try launchFixture()
        app.typeText("blocked\n")
        expectTerminalOutput("input requested", in: app)
        return app
    }

    @MainActor
    func openFind(in app: XCUIApplication) -> XCUIElement {
        app.typeKey("f", modifierFlags: .command)
        let search = app.searchFields["Find in Terminal"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        return search
    }

    @MainActor
    func openPanePicker(in app: XCUIApplication) -> XCUIElement {
        app.typeKey("p", modifierFlags: [.command, .shift])
        let search = app.searchFields["Search panes"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        return search
    }

    @MainActor
    func verifyCheckedLineContrast(in app: XCUIApplication) throws {
        let label = app.staticTexts["Showing line 2"]
        XCTAssertEqual(label.value as? String, "Line 2")
        guard app.state == .runningForeground else { return XCTFail("Check lost focus") }
        let screenshot = label.screenshot()
        XCTAssertEqual(app.state, .runningForeground)
        let image = try XCTUnwrap(NSBitmapImageRep(data: screenshot.pngRepresentation)?.cgImage)
        let sample = try XCTUnwrap(SheetTextContrast(image, text: "Line 2"))
        let evidence = XCTAttachment(screenshot: screenshot)
        evidence.name = String(format: "Checked line contrast %.2f to 1.png", sample.minimumRatio)
        evidence.lifetime = .keepAlways
        add(evidence)
        print("Checked line measured \(sample.minimumRatio):1")
        XCTAssertTrue(sample.passes)
    }

    @MainActor
    private func verifiedSheetText(
        _ element: XCUIElement, in sheet: XCUIElement, app: XCUIApplication, labels: Set<String>,
        folder: String?
    ) -> Bool {
        // Require the same unique label in this sheet before sampling its pixels.
        guard let text = checkedLabel(element, labels),
            !element.frame.isEmpty, sheet.frame.contains(element.frame)
        else { return false }
        let matches = sheet.staticTexts.matching(NSPredicate(format: "value == %@", text))
        guard matches.count == 1, matches.element.frame == element.frame else { return false }

        // Element screenshots can capture the window covering the sheet.
        guard app.state == .runningForeground else { return false }
        let screenshot = element.screenshot()
        let rendered = wrappedFolder(in: text, folder: folder, width: element.frame.width)
        let copyReport =
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
            && text.hasPrefix("Live terminal Copy totals as of opening this sheet.")
        guard app.state == .runningForeground,
            let image = NSBitmapImageRep(data: screenshot.pngRepresentation)?.cgImage,
            let contrast = SheetTextContrast(image, text: rendered, tahoeCopyReport: copyReport)
        else { return false }
        let evidence = XCTAttachment(screenshot: screenshot)
        evidence.name = String(format: "Sheet label contrast %.2f to 1.png", contrast.minimumRatio)
        evidence.lifetime = .keepAlways
        add(evidence)
        print("Sheet text measured \(contrast.minimumRatio):1 for \(text)")
        return contrast.passes
    }

    @MainActor
    private func checkedLabel(_ element: XCUIElement, _ labels: Set<String>) -> String? {
        guard let text = element.value as? String else { return nil }
        if labels.contains(text) { return text }
        let data = element.screenshot().pngRepresentation
        let sample = NSBitmapImageRep(data: data)?.cgImage.flatMap {
            SheetTextContrast($0, text: text)
        }
        XCTFail("Unexpected label \(text.prefix(60)), measured \(sample?.minimumRatio ?? 0)")
        return nil
    }
}
