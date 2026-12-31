// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func choosingAPaneFromAnUnpairedQuestionPreservesTheDraft(direction: SplitDirection)
        async throws
    {
        let split = try makeSharingSplit(direction: direction)
        try await split.begin()
        let frame = split.window.frame
        let draft = try split.ask()
        let prompt = draft.prompt
        try split.chooseFromDraft(draft: draft, direction: direction)
        try #require(split.window.firstResponder === split.human.view)
        try #require(split.controller.draftPairing?.recipient?.pane?.session === split.recipient)
        try #require(split.window.frame == frame)
        try #require(split.panel != nil)
        try #require(split.window.sharingSidebar?.current?.sharing === draft)
        try #require(draft.prompt.utf8.elementsEqual(prompt.utf8) && draft.lastQueued == nil)
        try #require(try split.control("Review Draft").isEnabled)
        try #require(try split.control("Copy for Agent").isEnabled)
        try split.checkUndisclosed()
        try #require(split.human.process.sendCount == 1)
    }

    enum QuestionEdit: CaseIterable { case blank, caret, selection }

    @Test(arguments: QuestionEdit.allCases)
    func choosingADestinationKeepsTheActiveQuestionAndSelection(edit: QuestionEdit) async throws {
        let split = try makeSharingSplit()
        try await split.begin()
        let (_, draft) = try split.fixture.openQuestion()
        let editor = try draft.editQuestion()
        if edit != .blank {
            editor.insertText("A🐇 B?", replacementRange: editor.selectedRange())
            editor.setSelectedRange(NSRange(location: 4, length: edit == .caret ? 0 : 1))
        }
        let selection = editor.selectedRange()
        try split.chooseFromDraft(draft: draft, direction: .right)
        try #require(split.panel?.approval == nil)
        let focused = try #require(draft.question.currentEditor() as? NSTextView)
        try #require(
            split.window.firstResponder === focused && focused.selectedRange() == selection)
        try split.continueQuestion(edit, editor: focused, draft: draft)
    }

    @Test
    func choosingFromASplitAppearsAndRetiresWithTheSecondPane() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let reader = try fixture.shareAndResume()
        let draft = try #require(reader.sharing)
        let controller = try #require(
            session.view.window?.windowController as? TerminalWindowController)
        try #require(draft.splitTools.isHidden && draft.standaloneTools?.isHidden == false)
        let window = try #require(controller.terminalWindow)
        try fixture.app.press(.splitRight, in: window)
        let other = try #require(controller.activePane.session as? PrismSession)
        try await expectOutput("Café", in: other.terminal.string)
        try #require(other !== session && draft.standaloneTools?.isHidden == true)
        try #require(
            !draft.splitTools.isHidden && alertButton("Choose Pane", in: reader.view) != nil)
        try fixture.app.press(.close, in: window)
        try #require(controller.terminalPanes.count == 1)
        #expect(draft.splitTools.isHidden && draft.standaloneTools?.isHidden == false)
        #expect(reader.sharing === draft && session.process.sendCount == 0)
    }
}

extension SharingSplit {
    fileprivate func continueQuestion(
        _ edit: TerminalWindowTests.QuestionEdit, editor: NSTextView,
        draft: TerminalSelectionSharing
    ) throws {
        let expected: String =
            switch edit {
            case .blank: "x"
            case .caret: "A🐇 xB?"
            case .selection: "A🐇 x?"
            }
        try app.type(.x, in: editor)
        try #require(draft.question.stringValue == expected)
        try checkUndisclosed()
        try app.type(.enter, in: editor)
        let insert = try control("Insert Draft")
        try #require(window.firstResponder === insert)
        try checkUndisclosed()
    }

    func chooseFromDraft(draft: TerminalSelectionSharing, direction: SplitDirection) throws {
        let sidebar = try #require(window.sharingSidebar)
        try #require(sidebar.panel == nil && sidebar.recipient == nil)
        try #require(!draft.splitTools.isHidden && draft.standaloneTools?.isHidden == true)
        try #require(try control("Copy for Agent").isEnabled)
        try #require(alertButton("Review Draft", in: sidebar) == nil)
        let choose = try control("Choose Pane")
        try #require(choose.accessibilityLabel() == "Draft destination")
        let menu = try self.menu(for: "Choose Pane")
        try #require(menu.item(withTitle: "Disconnect") == nil)
        let position = direction.panePositionLabel(isPrimary: false)
        let item = try #require(menu.item(withTitle: position))
        try #require(item.isEnabled)
        try checkUndisclosed()
        menu.performActionForItem(at: menu.index(of: item))
    }
}
