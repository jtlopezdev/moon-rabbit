// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func describeSheetFinding(
        _ issue: XCUIAccessibilityAuditIssue, sheet: CGRect, title: CGRect
    ) {
        guard issue.auditType == .contrast else { return }
        let detail = issue.detailedDescription
        guard let element = issue.element, element.exists else {
            XCTFail("Sheet diagnostic: missing element, \(detail)")
            return
        }
        let text = (element.value as? String) ?? element.label
        let frame = element.frame
        guard frame != title || frame.intersects(sheet) else { return }
        let screenshot = element.screenshot()
        let image = NSBitmapImageRep(data: screenshot.pngRepresentation)?.cgImage
        let sample = image.flatMap { SheetTextContrast($0, text: text) }
        let ratio = sample.map { String(format: "%.2f", $0.minimumRatio) } ?? "unknown"
        let metrics = "width \(image?.width ?? 0) ratio \(ratio)"
        let geometry = "element \(frame) title \(title) sheet \(sheet)"
        let description = "\(element.elementType) \(text.prefix(48))"
        XCTFail("Sheet diagnostic: \(description) \(detail) \(metrics) \(geometry)")
    }
}
