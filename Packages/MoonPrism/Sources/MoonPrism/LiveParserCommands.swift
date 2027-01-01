// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LiveToken {
    static func operatingSystemCommand(_ bytes: [UInt8], bell: Bool) -> Self? {
        guard let separator = bytes.firstIndex(of: 59), separator > 0,
            let command = number(bytes[..<separator])
        else { return nil }
        let source = bytes[(separator + 1)...]
        let status = command == 7501
        if status && (separator != 4 || source.count > 4_087) { return nil }
        let text = String(decoding: source, as: UTF8.self)
        guard text.utf8.elementsEqual(source),
            !text.unicodeScalars.contains(where: {
                $0.properties.generalCategory == .control
                    && !(status && (9...13).contains($0.value))
            })
        else { return nil }
        return .osc(code: command, text: text, bell: bell)
    }

    static func modeQuery(_ bytes: [UInt8], final: UInt8) -> Self? {
        let privateMode = bytes.first == 63
        let digits = bytes.dropFirst(privateMode ? 1 : 0)
        guard final == 112, !digits.isEmpty, let mode = number(digits) else { return nil }
        return .csi(
            prefix: privateMode ? 63 : nil, parameters: [mode], final: final, intermediate: 36)
    }

    static func command(_ bytes: [UInt8], final: UInt8) -> Self? {
        var fields = bytes[...]
        var prefix: UInt8?
        if let first = fields.first, first >= 60 { prefix = fields.popFirst() }
        guard let parameters = parameters(fields, final: final) else { return nil }
        return .csi(prefix: prefix, parameters: parameters, final: final)
    }

    private static func parameters(_ fields: ArraySlice<UInt8>, final: UInt8) -> [Int]? {
        guard !fields.isEmpty else { return [] }
        var result = [Int]()
        var start = fields.startIndex
        // Treat the end as a separator so a trailing empty field contributes zero.
        for end in fields.startIndex...fields.endIndex
        where end == fields.endIndex || fields[end] == 59 {
            let field = fields[start..<end]
            if let value = number(field) {
                result.append(value)
            } else {
                guard let values = subparameters(field, final: final) else { return nil }
                result.append(contentsOf: values)
            }
            guard result.count <= 64 else { return nil }
            start = end + 1
        }
        return result
    }

    static func number(_ digits: ArraySlice<UInt8>) -> Int? {
        var value = 0
        for byte in digits {
            guard (48...57).contains(byte) else { return nil }
            value = value * 10 + Int(byte - 48)
            guard value <= 65_535 else { return nil }
        }
        return value
    }

    private static func subparameters(_ field: ArraySlice<UInt8>, final: UInt8) -> [Int]? {
        guard final == 109, field.contains(58) else { return nil }
        var values = [Int]()
        for part in field.split(separator: 58, omittingEmptySubsequences: false) {
            guard let value = number(part) else { return nil }
            values.append(value)
        }
        return rendition(values)
    }

    // Only normalize recognized SGR subparameters. Treating every colon
    // as a semicolon could turn a style parameter into a different command.
    private static func rendition(_ values: [Int]) -> [Int]? {
        switch (values[0], values[1], values.count) {
        case (4, 0...5, 2):
            return values[1] == 0 ? [24] : [4]
        case (38, 5, 3), (48, 5, 3), (58, 5, 3), (38, 2, 5), (48, 2, 5), (58, 2, 5):
            return values
        case (38, 2, 6), (48, 2, 6), (58, 2, 6):
            guard values[2] == 0 else { return nil }
            return [values[0], 2] + values.suffix(3)
        default:
            return nil
        }
    }
}
