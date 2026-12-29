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
        let metrics = "width \(image?.width ?? 0) ratio \(ratio) \(dominantColors(image))"
        let geometry = "element \(frame) title \(title) sheet \(sheet)"
        let description = "\(element.elementType) \(text.prefix(48))"
        XCTFail("Sheet diagnostic: \(description) \(detail) \(metrics) \(geometry)")
    }

    private func dominantColors(_ image: CGImage?) -> String {
        guard let image else { return "" }
        let bitmap = NSBitmapImageRep(cgImage: image)
        var colors: [String: Int] = [:]
        for row in 0..<image.height {
            for column in 0..<image.width {
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
                else { continue }
                let channels = [color.redComponent, color.greenComponent, color.blueComponent]
                let key = channels.map { String(format: "%02x", Int($0 * 255)) }.joined()
                colors[key, default: 0] += 1
            }
        }
        return colors.sorted { $0.value > $1.value }.prefix(4)
            .map { "\($0.key)=\($0.value)" }.joined(separator: ",")
    }
}
