// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import Testing

struct SheetTextContrastTests {
    @Test
    func limitsPixelVerificationToReproducedVersionsAndLabels() {
        func labels(_ major: Int, _ minor: Int, _ patch: Int) -> Set<String> {
            let version = OperatingSystemVersion(
                majorVersion: major, minorVersion: minor, patchVersion: patch)
            return SheetTextContrast.labels(
                on: version, tahoe: ["Counting is paused"], macOS27: ["Counting is on"])
        }
        #expect(labels(26, 5, 0).isEmpty)
        #expect(labels(26, 5, 1) == ["Counting is paused"])
        #expect(labels(26, 5, 2).isEmpty)
        #expect(labels(26, 6, 1).isEmpty)
        #expect(labels(27, 3, 0) == ["Counting is on"])
        #expect(labels(27, 3, 1) == ["Counting is on"])
        #expect(labels(27, 4, 0).isEmpty)
    }

    @Test
    func usesUnroundedSRGBContrastInBothAppearances() throws {
        let dark = try sample(background: 0, ink: 255)
        #expect(abs(dark.minimumRatio - 21) <= 0.001)
        #expect(dark.passes)
        #expect(try sample(background: 255, ink: 118).passes)
        #expect(try !sample(background: 255, ink: 119).passes)
        #expect(try !sample(background: 128, ink: 235).passes)
    }

    @Test
    func usesTheLessFavorableInteriorBackground() throws {
        let image = try bitmap { context in
            fill(CGRect(x: 0, y: 1, width: 40, height: 8), gray: 246, in: context)
            fill(CGRect(x: 2, y: 2, width: 30, height: 6), gray: 118, in: context)
        }
        let result = try #require(SheetTextContrast(image, text: "Interior"))
        #expect(abs(result.minimumRatio - 4.203) <= 0.001)
        #expect(!result.passes)
    }

    @Test
    func rejectsMissingWrappedLinesAndTotals() throws {
        let wrapped = try bitmap(height: 18) { context in
            fill(CGRect(x: 2, y: 10, width: 30, height: 6), gray: 0, in: context)
            fill(CGRect(x: 2, y: 2, width: 30, height: 6), gray: 248, in: context)
        }
        #expect(SheetTextContrast(wrapped, text: "Wrapped explanation") == nil)
        // Two introductory lines, a blank line, then four individual totals.
        let text = "Wrapped introduction\n\nFirst\nSecond\nThird\nLast"
        for missing in [nil, 2, 18, 42, 50] {
            let image = try bitmap(height: 58) { context in
                for y in [2, 10, 18, 26, 42, 50] {
                    let line = CGRect(x: 2, y: y, width: 30, height: 6)
                    fill(line, gray: y == missing ? 248 : 0, in: context)
                }
            }
            let passes = SheetTextContrast(image, text: text)?.passes == true
            #expect(passes == (missing == nil), "Missing y = \(String(describing: missing))")
        }
    }

    @Test
    func everyLineAndSeparatedRunNeedsLegibleStrokes() throws {
        let good = CGRect(x: 2, y: 2, width: 22, height: 5)
        let missing = try bitmap { context in
            fill(good, gray: 0, in: context)
            fill(CGRect(x: 27, y: 2, width: 10, height: 5), gray: 248, in: context)
        }
        #expect(SheetTextContrast(missing, text: "Rename Tab") == nil)
        for faint in [
            CGRect(x: 27, y: 2, width: 10, height: 5),
            CGRect(x: 2, y: 10, width: 10, height: 5),
        ] {
            let image = try bitmap(height: Int(faint.maxY) + 2) { context in
                fill(good, gray: 0, in: context)
                fill(faint, gray: 180, in: context)
            }
            let result = try #require(SheetTextContrast(image, text: "Two runs"))
            #expect(!result.passes)
        }
    }

    @Test
    func outliersCannotRescueFaintText() throws {
        let image = try bitmap { context in
            fill(CGRect(x: 2, y: 2, width: 20, height: 6), gray: 180, in: context)
            fill(CGRect(x: 4, y: 2, width: 1, height: 6), gray: 0, in: context)
        }
        let result = try #require(SheetTextContrast(image, text: "Faint"))
        #expect(!result.passes)
    }

    @Test
    func rejectsMissingInkLinesAndAmbiguousBackgrounds() throws {
        let stroke = CGRect(x: 2, y: 3, width: 20, height: 5)
        let label = try bitmap { fill(stroke, gray: 0, in: $0) }
        #expect(SheetTextContrast(label, text: "Heading\nMissing") == nil)
        let blank = try bitmap()
        #expect(SheetTextContrast(blank, text: "Blank") == nil)
        let speck = try bitmap { fill(CGRect(x: 4, y: 4, width: 1, height: 1), gray: 0, in: $0) }
        #expect(SheetTextContrast(speck, text: "Missing") == nil)
        let uneven = try bitmap { context in
            fill(stroke, gray: 0, in: context)
            fill(CGRect(x: 0, y: 0, width: 40, height: 1), gray: 150, in: context)
        }
        #expect(SheetTextContrast(uneven, text: "Uneven") == nil)
        let transparent = try bitmap { context in
            fill(stroke, gray: 0, in: context)
            context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        #expect(SheetTextContrast(transparent, text: "Transparent") == nil)
    }

    private func sample(background: Int, ink: Int) throws -> SheetTextContrast {
        let image = try bitmap(background: background) { context in
            fill(CGRect(x: 2, y: 2, width: 30, height: 6), gray: ink, in: context)
        }
        return try #require(SheetTextContrast(image, text: "Sample"))
    }

    private func bitmap(
        background: Int = 255, height: Int = 10, draw: (CGContext) -> Void = { _ in }
    ) throws
        -> CGImage
    {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: 40, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        fill(CGRect(x: 0, y: 0, width: 40, height: height), gray: background, in: context)
        draw(context)
        return try #require(context.makeImage())
    }

    private func fill(_ rect: CGRect, gray: Int, in context: CGContext) {
        let value = CGFloat(gray) / 255
        context.setFillColor(red: value, green: value, blue: value, alpha: 1)
        context.fill(rect)
    }
}
