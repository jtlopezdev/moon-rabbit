// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import XCTest

final class SheetTextContrastTests: XCTestCase {
    func testUsesUnroundedSRGBContrastInBothAppearances() throws {
        let dark = try sample(background: 0, ink: 255)
        XCTAssertEqual(dark.minimumRatio, 21, accuracy: 0.001)
        XCTAssertTrue(dark.passes)
        XCTAssertTrue(try sample(background: 255, ink: 118).passes)
        XCTAssertFalse(try sample(background: 255, ink: 119).passes)
        XCTAssertFalse(try sample(background: 128, ink: 235).passes)
    }

    func testUsesTheLessFavorableInteriorBackground() throws {
        let image = try bitmap { context in
            fill(CGRect(x: 0, y: 1, width: 40, height: 8), gray: 246, in: context)
            fill(CGRect(x: 2, y: 2, width: 30, height: 6), gray: 118, in: context)
        }
        let result = try XCTUnwrap(SheetTextContrast(image, text: "Interior"))
        XCTAssertEqual(result.minimumRatio, 4.203, accuracy: 0.001)
        XCTAssertFalse(result.passes)
    }

    func testRejectsMissingWrappedLinesAndTotals() throws {
        let wrapped = try bitmap(height: 18) { context in
            fill(CGRect(x: 2, y: 10, width: 30, height: 6), gray: 0, in: context)
            fill(CGRect(x: 2, y: 2, width: 30, height: 6), gray: 248, in: context)
        }
        XCTAssertNil(SheetTextContrast(wrapped, text: "Wrapped explanation"))
        // Two introductory lines, a blank line, then four individual totals.
        let text = "Wrapped introduction\n\nFirst\nSecond\nThird\nLast"
        for missing in [nil, 2, 18, 42, 50] {
            let image = try bitmap(height: 58) { context in
                for y in [2, 10, 18, 26, 42, 50] {
                    let line = CGRect(x: 2, y: y, width: 30, height: 6)
                    fill(line, gray: y == missing ? 248 : 0, in: context)
                }
            }
            XCTAssertEqual(SheetTextContrast(image, text: text)?.passes == true, missing == nil)
        }
    }

    func testEveryLineAndSeparatedRunNeedsLegibleStrokes() throws {
        let good = CGRect(x: 2, y: 2, width: 22, height: 5)
        let missing = try bitmap { context in
            fill(good, gray: 0, in: context)
            fill(CGRect(x: 27, y: 2, width: 10, height: 5), gray: 248, in: context)
        }
        XCTAssertNil(SheetTextContrast(missing, text: "Rename Tab"))
        for faint in [
            CGRect(x: 27, y: 2, width: 10, height: 5),
            CGRect(x: 2, y: 10, width: 10, height: 5),
        ] {
            let image = try bitmap(height: Int(faint.maxY) + 2) { context in
                fill(good, gray: 0, in: context)
                fill(faint, gray: 180, in: context)
            }
            let result = try XCTUnwrap(SheetTextContrast(image, text: "Two runs"))
            XCTAssertFalse(result.passes)
        }
    }

    func testOutliersCannotRescueFaintText() throws {
        let image = try bitmap { context in
            fill(CGRect(x: 2, y: 2, width: 20, height: 6), gray: 180, in: context)
            fill(CGRect(x: 4, y: 2, width: 1, height: 6), gray: 0, in: context)
        }
        XCTAssertFalse(try XCTUnwrap(SheetTextContrast(image, text: "Faint")).passes)
    }

    func testRejectsMissingInkLinesAndAmbiguousBackgrounds() throws {
        let stroke = CGRect(x: 2, y: 3, width: 20, height: 5)
        let label = try bitmap { fill(stroke, gray: 0, in: $0) }
        XCTAssertNil(SheetTextContrast(label, text: "Heading\nMissing"))
        let blank = try bitmap()
        XCTAssertNil(SheetTextContrast(blank, text: "Blank"))
        let speck = try bitmap { fill(CGRect(x: 4, y: 4, width: 1, height: 1), gray: 0, in: $0) }
        XCTAssertNil(SheetTextContrast(speck, text: "Missing"))
        let uneven = try bitmap { context in
            fill(stroke, gray: 0, in: context)
            fill(CGRect(x: 0, y: 0, width: 40, height: 1), gray: 150, in: context)
        }
        XCTAssertNil(SheetTextContrast(uneven, text: "Uneven"))
        let transparent = try bitmap { context in
            fill(stroke, gray: 0, in: context)
            context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        XCTAssertNil(SheetTextContrast(transparent, text: "Transparent"))
    }

    private func sample(background: Int, ink: Int) throws -> SheetTextContrast {
        let image = try bitmap(background: background) { context in
            fill(CGRect(x: 2, y: 2, width: 30, height: 6), gray: ink, in: context)
        }
        return try XCTUnwrap(SheetTextContrast(image, text: "Sample"))
    }

    private func bitmap(
        background: Int = 255, height: Int = 10, draw: (CGContext) -> Void = { _ in }
    ) throws
        -> CGImage
    {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: 40, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        fill(CGRect(x: 0, y: 0, width: 40, height: height), gray: background, in: context)
        draw(context)
        return try XCTUnwrap(context.makeImage())
    }

    private func fill(_ rect: CGRect, gray: Int, in context: CGContext) {
        let value = CGFloat(gray) / 255
        context.setFillColor(red: value, green: value, blue: value, alpha: 1)
        context.fill(rect)
    }
}
