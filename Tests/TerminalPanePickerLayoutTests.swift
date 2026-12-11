// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func longPickerLabelsLeaveRoomForSplitPositionAndStatus() throws {
        let folder = "~/" + String(repeating: "worktree/", count: 28) + "repository"
        let choice = TerminalPaneChoice(
            id: UUID(), title: String(repeating: "Long title ", count: 20), folder: folder,
            position: "Right pane", status: .resultReady, canReveal: false, question: nil)
        let cell = TerminalPanePickerCell(choice)
        let bounds = CGRect(x: 0, y: 0, width: 336, height: 46)
        cell.frame = bounds
        cell.layoutSubtreeIfNeeded()
        let stack = try #require(cell.subviews.first as? NSStackView)
        let labels = stack.arrangedSubviews.compactMap { $0 as? NSStackView }
            .flatMap(\.arrangedSubviews).compactMap { $0 as? NSTextField }
        for text in ["Right pane", "Result Ready", "Dialog open"] {
            let label = try #require(labels.first { $0.stringValue == text })
            #expect(label.frame.width >= label.intrinsicContentSize.width - 1)
            #expect(bounds.contains(label.convert(label.bounds, to: cell)))
        }
        let path = try #require(labels.first { $0.stringValue == folder })
        #expect(path.frame.width < path.intrinsicContentSize.width)
    }

    @Test
    func longPickerQuestionFitsAndExposesItsFullText() throws {
        let question = String(repeating: "Do you want to proceed? ", count: 60)
        let pane = TerminalPaneChoice(
            id: UUID(), title: "Review", folder: nil, position: nil, status: .needsInput,
            canReveal: true, question: question)
        let bounds = CGRect(x: 0, y: 0, width: 336, height: 64)
        let cell = TerminalPanePickerCell(pane)
        cell.frame = bounds
        cell.layoutSubtreeIfNeeded()
        let stack = try #require(cell.subviews.first as? NSStackView)
        let line = try #require(stack.arrangedSubviews.last as? NSStackView)
        let label = try #require(line.arrangedSubviews.first as? NSTextField)
        #expect(bounds.contains(label.convert(label.bounds, to: cell)))
        #expect(label.frame.width < label.intrinsicContentSize.width)
        #expect(label.toolTip == question)
        #expect(label.cell?.accessibilityValue() as? String == question)
    }

    @Test
    func pickerQuestionWithSeparatorsFitsOnOneLine() throws {
        let report = ProgramStatus(
            id: "prompt", state: .blocked, isAcknowledged: false,
            question: "First\u{2028}Second\u{2029}Third\u{2028}Fourth")
        let question = try #require(ProgramAttention.question(for: [report]))
        let pane = TerminalPaneChoice(
            id: UUID(), title: "Review", folder: nil, position: "Left pane", status: .needsInput,
            canReveal: true, question: question)
        let bounds = CGRect(x: 0, y: 0, width: 336, height: 64)
        let cell = TerminalPanePickerCell(pane)
        cell.frame = bounds
        cell.layoutSubtreeIfNeeded()
        let stack = try #require(cell.subviews.first as? NSStackView)
        let line = try #require(stack.arrangedSubviews.last as? NSStackView)
        let label = try #require(line.arrangedSubviews.first as? NSTextField)
        #expect(bounds.contains(label.convert(label.bounds, to: cell)))
        #expect(label.cell?.usesSingleLineMode == true)
        #expect(label.stringValue == "First Second Third Fourth")
    }
}
