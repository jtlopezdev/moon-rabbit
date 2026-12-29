// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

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
        let measurements = lines.compactMap { Self.measureLine($0, width: width) }
        guard measurements.count == lines.count,
            Self.matchesLayout(lines, height: image.height, text: text),
            measurements.map(\.words).reduce(0, +)
                == text.split(whereSeparator: \.isWhitespace).count,
            let minimum = measurements.map(\.ratio).min()
        else { return nil }
        minimumRatio = minimum
    }

    private static func matchesLayout(
        _ lines: [ArraySlice<[Double]>], height: Int, text: String
    ) -> Bool {
        // A missing wrapped line leaves a full line of space. Only the blank
        // paragraph break before the Copy totals should have that much space.
        guard let first = lines.first, let last = lines.last, let band = lines.map(\.count).max(),
            first.startIndex < band, height - last.endIndex < band
        else { return false }
        let gaps = zip(lines, lines.dropFirst()).map { $1.startIndex - $0.endIndex }
        let breaks = gaps.indices.filter { gaps[$0] >= band }
        let paragraphs = text.components(separatedBy: "\n\n")
        guard breaks.count + 1 == paragraphs.count, gaps.allSatisfy({ $0 < 2 * band })
        else { return false }
        let ends = breaks.map { $0 + 1 } + [lines.count]
        var start = 0
        for (paragraph, end) in zip(paragraphs, ends) {
            guard end - start >= paragraph.split(separator: "\n").count else { return false }
            start = end
        }
        return true
    }

    private static func inkRatios(_ samples: [Double], width: Int) -> [Double]? {
        // Estimate the backing from both margins, then include every interior
        // pixel treated as background in the least favorable contrast estimate.
        let margins = samples.prefix(width) + samples.suffix(width)
        guard let lower = margins.min(), let upper = margins.max(),
            (upper + 0.05) / (lower + 0.05) < 1.1
        else { return nil }
        let background = samples.filter { value in
            max((lower + 0.05) / (value + 0.05), (value + 0.05) / (upper + 0.05)) < 1.1
        }
        guard background.count > samples.count / 2,
            let low = background.min(), let high = background.max()
        else { return nil }
        return samples.map { value in
            max(1, (low + 0.05) / (value + 0.05), (value + 0.05) / (high + 0.05))
        }
    }

    private static func measureLine(_ rows: ArraySlice<[Double]>, width: Int)
        -> (words: Int, ratio: Double)?
    {
        let columns = (0..<width).map { x in
            rows.map { $0[x] }.filter { $0 > 1 }
        }
        guard rows.count > 1, columns.joined().count >= max(2, width / 2) else { return nil }
        let runs = columns.split(whereSeparator: \.isEmpty)
        // On these stock labels, word gaps are wider than a fifth of the ink
        // height. Check for whole words that faded into the background.
        let spaces = zip(runs, runs.dropFirst()).count { left, right in
            right.startIndex - left.endIndex > rows.count / 5
        }
        let ratios = runs.map { run in
            // Require at least a third of ink pixels to reach the text minimum.
            // This allows softened edges without relying on the strongest pixel.
            let ink = run.joined().sorted()
            return ink[ink.count * 2 / 3]
        }
        guard let minimum = ratios.min() else { return nil }
        return (spaces + 1, minimum)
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

extension SheetTextContrast {
    // Stock NSAlert text triggered contrast findings on Tahoe 26.5.1 in
    // Xcode Cloud and in a standalone 27.3 app. Keep the reproductions separate.
    static func labels(
        on version: OperatingSystemVersion, tahoe: Set<String>, macOS27: Set<String>
    ) -> Set<String> {
        switch (version.majorVersion, version.minorVersion, version.patchVersion) {
        case (26, 5, 1): tahoe
        case (27, 3, _): macOS27
        default: []
        }
    }
}

extension SheetTextContrast {
    static func describe(_ image: CGImage, text: String) -> String {
        let width = image.width
        guard let samples = luminances(in: image) else { return "Transparent sample" }
        let margins = samples.prefix(width) + samples.suffix(width)
        guard let ratios = inkRatios(samples, width: width) else {
            return "Margins \(margins.min() ?? 0) to \(margins.max() ?? 0)"
        }
        let rows = stride(from: 0, to: ratios.count, by: width).map { start in
            Array(ratios[start..<(start + width)])
        }
        let lines = rows.split { row in row.allSatisfy { $0 == 1 } }
        let words = text.split(whereSeparator: \.isWhitespace).count
        let layout = matchesLayout(lines, height: image.height, text: text)
        let stats = lines.map { details($0, width: width) }
        return "Layout \(layout), \(words) words, \(width)x\(image.height) "
            + stats.joined(separator: " / ")
    }

    private static func details(_ rows: ArraySlice<[Double]>, width: Int) -> String {
        let columns = (0..<width).map { x in rows.map { $0[x] }.filter { $0 > 1 } }
        let runs = columns.split(whereSeparator: \.isEmpty)
        let gaps = zip(runs, runs.dropFirst()).map { $1.startIndex - $0.endIndex }
        let stats = measureLine(rows, width: width)
        let ratio = String(format: "%.2f", stats?.ratio ?? 0)
        let ink = columns.joined().count
        let span = "\(runs.first?.startIndex ?? 0)-\(runs.last?.endIndex ?? 0)"
        let line =
            "\(rows.startIndex)+\(rows.count) \(ink)px \(span) \(stats?.words ?? 0)w \(ratio)"
        return line + " gaps " + gaps.map(String.init).joined(separator: ",")
    }
}
