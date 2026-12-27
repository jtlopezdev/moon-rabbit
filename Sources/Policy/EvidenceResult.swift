// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The client verifies identity. The reader can compare two opaque keys
/// within a single receipt but cannot use one to fetch anything.
struct EvidenceSource: Equatable, Sendable {
    struct ID: Equatable, Sendable {
        private let bytes: Data
        init(_ key: String) { bytes = Data(key.utf8) }
    }

    struct Command: Equatable, Sendable {
        let directory: String
        let exit: Int

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.exit == rhs.exit && lhs.directory.utf8.elementsEqual(rhs.directory.utf8)
        }
    }

    let id: ID
    let label: String
    let output: String
    let command: Command?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.command == rhs.command
            && lhs.label.utf8.elementsEqual(rhs.label.utf8)
            && lhs.output.utf8.elementsEqual(rhs.output.utf8)
    }
}

/// Reopening frozen evidence must preserve literal spelling and UTF-16
/// row positions, even for canonically equivalent text.
struct EvidenceResult: Equatable, Sendable {
    let answer: String
    let sources: [EvidenceSource]

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.answer.utf8.elementsEqual(rhs.answer.utf8) && lhs.sources == rhs.sources
    }
}
