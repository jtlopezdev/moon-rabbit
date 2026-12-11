// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum TerminalAttentionPresentation {
    static func notificationBody(
        customTitle: String?, directory: String?, splitPosition: String?
    ) -> String {
        let folder = TerminalTabTitle.label(
            directory: directory, homeDirectory: "", shellName: "Terminal")
        let source = shortLabel(customTitle) ?? shortLabel(folder) ?? "Terminal"
        return splitPosition.map { "\(source) · \($0)" } ?? source
    }

    static func dockBadgeLabel(blockedPaneCount: Int) -> String? {
        blockedPaneCount > 0 ? String(blockedPaneCount) : nil
    }

    static func questionText(_ message: String) -> String? {
        // Interlinear annotation controls mark ranges without adding visible text.
        let plain = String(message.unicodeScalars.filter { !(0xfff9...0xfffb).contains($0.value) })
        let line = plain.split(whereSeparator: \.isNewline).joined(separator: " ")
        // Keep joiners and variation selectors inside visible graphemes.
        let text = line.map { character in
            let scalars = character.unicodeScalars
            if scalars.contains(where: isQuestionContent) { return String(character) }
            return String(scalars.filter(isQuestionSpacing))
        }.joined().trimmingCharacters(in: .whitespaces)
        return text.unicodeScalars.contains(where: isQuestionContent) ? text : nil
    }

    private static func isQuestionContent(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isDefaultIgnorableCodePoint && !isQuestionSpacing(scalar)
    }

    private static func isQuestionSpacing(_ scalar: Unicode.Scalar) -> Bool {
        // Braille Pattern Blank occupies a cell without adding a visible dot.
        scalar.properties.isWhitespace || scalar == "\u{2800}"
    }

    private static func shortLabel(_ candidate: String?) -> String? {
        guard let candidate else { return nil }
        let disallowed = CharacterSet.controlCharacters.union(.newlines)
        let scalars = candidate.unicodeScalars.prefix(64).map {
            disallowed.contains($0) ? " " : $0
        }
        return TerminalTabTitle.explicit(String(String.UnicodeScalarView(scalars)))
    }
}
