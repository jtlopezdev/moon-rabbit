// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func verifiedSheetText(
        _ element: XCUIElement, in sheet: XCUIElement, app: XCUIApplication, labels: Set<String>
    ) -> Bool {
        // Stock NSAlert text produced contrast findings in a standalone 27.3 app.
        // Require the same unique label in this sheet before sampling its pixels.
        let version = ProcessInfo.processInfo.operatingSystemVersion
        guard !labels.isEmpty, version.majorVersion == 27, version.minorVersion == 3,
            let text = element.value as? String, labels.contains(text),
            !element.frame.isEmpty, sheet.frame.contains(element.frame)
        else { return false }
        let matches = sheet.staticTexts.matching(NSPredicate(format: "value == %@", text))
        guard matches.count == 1, matches.element.frame == element.frame else { return false }

        // Element screenshots can capture the window covering the sheet.
        guard app.state == .runningForeground else { return false }
        let screenshot = element.screenshot()
        guard app.state == .runningForeground,
            let image = NSBitmapImageRep(data: screenshot.pngRepresentation)?.cgImage,
            let contrast = SheetTextContrast(image, text: text)
        else { return false }
        let evidence = XCTAttachment(screenshot: screenshot)
        evidence.name = String(format: "Sheet label contrast %.2f to 1.png", contrast.minimumRatio)
        evidence.lifetime = .keepAlways
        add(evidence)
        print("Sheet text measured \(contrast.minimumRatio):1 for \(text)")
        return contrast.passes
    }
}

struct SheetTextContrast {
    let minimumRatio: Double
    var passes: Bool { minimumRatio >= 4.5 }

    init?(_ image: CGImage, text: String) {
        let width = image.width
        guard let samples = Self.luminances(in: image),
            let ratios = Self.inkRatios(samples, width: width)
        else { return nil }
        let rows = stride(from: 0, to: ratios.count, by: width).map { start in
            Array(ratios[start..<(start + width)])
        }
        let lines = rows.split { row in row.allSatisfy { $0 == 1 } }
        guard lines.count >= text.split(separator: "\n").count,
            let minimum = lines.map({ Self.lineRatio($0, width: width) }).min(),
            minimum > 0
        else { return nil }
        minimumRatio = minimum
    }

    private static func inkRatios(_ samples: [Double], width: Int) -> [Double]? {
        // Require clear, nearly uniform margins. Use the less favorable edge
        // of the background range for both light and dark text.
        let margins = samples.prefix(width) + samples.suffix(width)
        guard let low = margins.min(), let high = margins.max(),
            (high + 0.05) / (low + 0.05) < 1.1
        else { return nil }
        let ratios = samples.map { value in
            let ratio = max((low + 0.05) / (value + 0.05), (value + 0.05) / (high + 0.05))
            return ratio < 1.1 ? 1 : ratio
        }
        return ratios.count(where: { $0 == 1 }) > ratios.count / 2 ? ratios : nil
    }

    private static func lineRatio(_ rows: ArraySlice<[Double]>, width: Int) -> Double {
        // Separate runs at blank columns so a strong word cannot mask a faint one.
        let columns = (0..<width).map { x in
            rows.map { $0[x] }.filter { $0 > 1 }
        }
        guard rows.count > 1, columns.joined().count >= max(2, width / 2) else { return 0 }
        let runs = columns.split(whereSeparator: \.isEmpty)
        return runs.map { run in
            // Require at least a third of ink pixels to reach the text minimum.
            // This allows softened edges without relying on the strongest pixel.
            let ink = run.joined().sorted()
            return ink[ink.count * 2 / 3]
        }.min() ?? 0
    }

    private static func luminances(in image: CGImage) -> [Double]? {
        let width = image.width
        let height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }
        let offsets = stride(from: 0, to: pixels.count, by: 4)
        guard offsets.allSatisfy({ pixels[$0 + 3] == 255 }) else { return nil }
        return offsets.map { index in
            0.2126 * linear(pixels[index]) + 0.7152 * linear(pixels[index + 1])
                + 0.0722 * linear(pixels[index + 2])
        }
    }

    private static func linear(_ byte: UInt8) -> Double {
        let value = Double(byte) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}
