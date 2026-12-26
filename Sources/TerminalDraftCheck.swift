// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalSelectionSharing {
    func configureCheckControls() {
        let edit = DraftButton(title: "Edit Draft", target: self, action: #selector(editDraft))
        let done = DraftButton(title: "Done", target: self, action: #selector(finishChecking))
        done.toolTip = "Return to the terminal (Escape)"
        checkControls.spacing = 5
        for button in [edit, done] {
            button.controlSize = .small
            checkControls.addArrangedSubview(button)
        }
        checkControls.isHidden = true
    }

    func displayCheck(_ checking: Bool) {
        if checking {
            disclosure.collapseForCheck()
            search.isHidden = true
        } else if !checkControls.isHidden {
            reader?.textView.returnFromCitation = nil
            disclosure.collapseForCheck()
        }
        choices.isHidden = checking || reader?.sidebar?.hasMultipleReadings != true
        reader?.status.font = Style.statusFont(checking: checking)
        disclosure.placeInFooter(checking ? checkControls : nil)
        checkControls.isHidden = !checking
        composerView?.isHidden = checking
    }

    @objc private func editDraft() {
        guard let panel = reader?.sidebar?.panel, panel.mode == .checking else { return }
        panel.expand()
        question.selectText(nil)
    }

    @objc private func finishChecking() {
        reader?.textView.cancelOperation(nil)
    }
}

extension TerminalDraftPanel {
    @objc func inspectLastQueued(_ sender: NSButton) {
        guard sender.window === window, !expanded, approval == nil,
            let reader = sidebar.current, let draft = reader.sharing, draft.lastQueued != nil
        else { return }
        checkCitation()
        window?.makeFirstResponder(reader.textView)
        draft.disclosure.inspectQueued()
        reader.reportSharingStatus("Last pasted prompt", visible: "Last paste")
    }

    override func cancelOperation(_ sender: Any?) {
        if let visit { return visit.done() }
        guard mode == .checking, let reader = sidebar.current else {
            return super.cancelOperation(sender)
        }
        reader.textView.cancelOperation(sender)
    }
}
