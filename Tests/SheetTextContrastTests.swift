// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

struct SheetTextContrastTests {
    typealias Stroke = (gray: Int?, x: Int, y: Int, width: Int, height: Int)
    @Test
    func limitsPixelVerificationToReproducedVersionsAndLabels() {
        let report = "Copy totals"
        let labels = SheetLabels(
            macOS27: ["Nothing Copied", report], tahoe: ["Counting is paused"],
            tahoeCopyReport: report)
        func version(_ major: Int, _ minor: Int, _ patch: Int) -> OperatingSystemVersion {
            OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
        }
        let tahoe = version(26, 5, 1)
        #expect(labels.layout(for: report, on: tahoe) == .tahoeCopyReport)
        #expect(labels.layout(for: report + " extra", on: tahoe) == nil)
        #expect(labels.layout(for: "Counting is paused", on: tahoe) == .standard)
        #expect(labels.layout(for: "Nothing Copied", on: tahoe) == nil)
        #expect(labels.layout(for: "Counting is paused", on: version(27, 3, 1)) == nil)
        #expect(labels.layout(for: report, on: version(27, 3, 0)) == .standard)
        #expect(labels.layout(for: report, on: version(27, 3, 1)) == .standard)
        for other in [version(26, 5, 0), version(26, 5, 2), version(26, 6, 1), version(27, 4, 0)] {
            #expect(labels.layout(for: report, on: other) == nil)
        }
    }

    // Gray levels and pixel rectangles are independent of the production line detector.
    struct Sample: CustomTestStringConvertible, Sendable {
        let text: String
        let strokes: [Stroke]
        let passes: Bool?
        var ratio: Double?
        var background = 255
        var height = 10
        var testDescription: String {
            "\(text.debugDescription) \(height)px ink \(strokes.compactMap(\.gray))"
        }

        static var cases: [Self] {
            let heading: Stroke = (0, 2, 3, 20, 5)
            let word: Stroke = (0, 2, 2, 22, 5)
            return [
                Self(
                    text: "Sample", strokes: [(255, 2, 2, 30, 6)], passes: true, ratio: 21,
                    background: 0),
                Self(text: "Sample", strokes: [(118, 2, 2, 30, 6)], passes: true),
                Self(text: "Sample", strokes: [(119, 2, 2, 30, 6)], passes: false),
                Self(text: "Sample", strokes: [(235, 2, 2, 30, 6)], passes: false, background: 128),
                Self(
                    text: "Interior", strokes: [(246, 0, 1, 40, 8), (118, 2, 2, 30, 6)],
                    passes: false, ratio: 4.203),
                Self(
                    text: "Wrapped explanation", strokes: [(0, 2, 10, 30, 6), (248, 2, 2, 30, 6)],
                    passes: nil, height: 18),
                Self(text: "Rename Tab", strokes: [word, (248, 27, 2, 10, 5)], passes: nil),
                Self(
                    text: "Two runs", strokes: [word, (180, 27, 2, 10, 5)], passes: false, height: 9
                ),
                Self(
                    text: "Two runs", strokes: [word, (180, 2, 10, 10, 5)], passes: false,
                    height: 17),
                Self(text: "Faint", strokes: [(180, 2, 2, 20, 6), (0, 4, 2, 1, 6)], passes: false),
                Self(text: "Heading\nMissing", strokes: [heading], passes: nil),
                Self(text: "Blank", strokes: [], passes: nil),
                Self(text: "Missing", strokes: [(0, 4, 4, 1, 1)], passes: nil),
                Self(text: "Uneven", strokes: [heading, (150, 0, 0, 40, 1)], passes: nil),
                Self(text: "Transparent", strokes: [heading, (nil, 0, 0, 1, 1)], passes: nil),
            ]
        }
    }

    @Test(arguments: Sample.cases)
    func contrastRequiresLegibleInkOnEveryRun(_ sample: Sample) throws {
        let image = try bitmap(background: sample.background, height: sample.height) { context in
            for (gray, x, y, width, height) in sample.strokes {
                let rect = CGRect(x: x, y: y, width: width, height: height)
                if let gray { fill(rect, gray: gray, in: context) } else { context.clear(rect) }
            }
        }
        let result = SheetTextContrast(image, text: sample.text)
        #expect(result?.passes == sample.passes)
        if let ratio = sample.ratio {
            let measured = try #require(result?.minimumRatio)
            #expect(abs(measured - ratio) <= 0.001)
        }
    }

    // Two introductory lines, a blank line, then four individual totals.
    @Test(arguments: [nil, 2, 10, 18, 26, 42, 50])
    func copyTotalsRequireEveryLine(missing: Int?) throws {
        let text = "Wrapped introduction\n\nFirst\nSecond\nThird\nLast"
        let image = try bitmap(height: 58) { context in
            for y in [2, 10, 18, 26, 42, 50] {
                let line = CGRect(x: 2, y: y, width: 30, height: 6)
                fill(line, gray: y == missing ? 248 : 0, in: context)
            }
        }
        #expect((SheetTextContrast(image, text: text)?.passes == true) == (missing == nil))
    }

    private func bitmap(
        background: Int = 255, width: Int = 40, height: Int = 10,
        draw: (CGContext) -> Void = { _ in }
    ) throws
        -> CGImage
    {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        fill(CGRect(x: 0, y: 0, width: width, height: height), gray: background, in: context)
        draw(context)
        return try #require(context.makeImage())
    }

    private func fill(_ rect: CGRect, gray: Int, in context: CGContext) {
        let value = CGFloat(gray) / 255
        context.setFillColor(red: value, green: value, blue: value, alpha: 1)
        context.fill(rect)
    }
}

extension SheetTextContrastTests {
    @Test
    func tahoeReportRequiresAllEightLinesAndLegibleWords() throws {
        let text = Array(repeating: "word", count: 32).joined(separator: " ")
        let image = try reportBitmap()
        #expect(SheetTextContrast(image, text: text) == nil)
        func sample(_ image: CGImage) -> SheetTextContrast? {
            SheetTextContrast(image, text: text, layout: .tahoeCopyReport)
        }
        #expect(sample(image)?.passes == true)
        #expect(try sample(reportBitmap(faint: 7))?.passes == false)
        #expect(try sample(reportBitmap(omitting: 4)) == nil)
        #expect(try sample(reportBitmap(offset: 1)) == nil)
        #expect(try sample(reportBitmap(moveWord: true)) == nil)
        #expect(SheetTextContrast(image, text: text + " missing", layout: .tahoeCopyReport) == nil)
    }

    private func reportBitmap(
        faint: Int? = nil, omitting: Int? = nil, offset: Int = 0, moveWord: Bool = false
    ) throws -> CGImage {
        try bitmap(width: 436, height: 346) { context in
            let counts = moveWord ? [5, 6, 4, 5, 3, 3, 3, 3] : [6, 5, 4, 5, 3, 3, 3, 3]
            for (line, count) in counts.enumerated() where line != omitting {
                let height = line == 5 || line == 7 ? 21 : 25
                let top = 11 + (line < 4 ? line : line + 1) * 38 + offset
                for word in 0..<count {
                    let rect = CGRect(
                        x: 4 + word * 60, y: 346 - top - height, width: 50, height: height)
                    fill(rect, gray: line == faint && word == 2 ? 180 : 48, in: context)
                }
            }
        }
    }
}
