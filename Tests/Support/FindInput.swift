// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm
import Testing

@testable import MoonRabbit

struct FindInput {
    let prompt: String

    var shell: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf '%s\n' '\#(prompt)'
            while IFS= read -r input; do
                printf 'got <%s>\n' "$input"
            done
            """#)
    }

    // Finish any partial line directly, without changing focus again.
    // An extra Return or even one stray character changes this transcript.
    @MainActor
    func expectLines(
        _ lines: [String], in pane: LocalProcessTerminalView, marker: String, pending: String = ""
    ) async throws {
        let expected = [prompt] + (lines + [pending + marker]).map { "got <\($0)>" }
        pane.send(txt: marker + "\r")
        let rows = 0..<expected.count
        try await waitFor("the final reply from the \(marker) pane") {
            pane.visibleRowsText(rows).last?.hasSuffix(">") == true
        }
        #expect(pane.visibleRowsText(rows) == expected)
    }
}
