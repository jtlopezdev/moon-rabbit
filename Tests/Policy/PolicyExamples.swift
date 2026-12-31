// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

/// Each row is a separate assertion, even if several rows have the same result.
func expectPolicy<Input, Output: Equatable>(
    _ decide: (Input) -> Output, _ examples: (Input, Output)...,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    for (input, expected) in examples {
        let result = decide(input)
        #expect(result == expected, "For \(input)", sourceLocation: sourceLocation)
    }
}
