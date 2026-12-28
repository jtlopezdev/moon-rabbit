// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

extension PrismState {
    mutating func frame() -> PrismFrame {
        revision &+= 1
        return (machine, revision)
    }

    mutating func acceptFind(
        _ sampled: UInt64, scroll: Int, retrying: Bool, displayed: UInt64?
    ) -> (TerminalFindAdmission, PrismFrame?) {
        let decision = TerminalFindAdmission.decide(
            sampled: sampled, live: mutation, retrying: retrying)
        guard decision == .apply else { return (decision, nil) }
        guard scroll != 0 || revision != displayed else { return (.apply, nil) }
        if scroll != 0 { machine.scroll(by: scroll) }
        return (.apply, frame())
    }

    // Decide routing and admit input together, even if drawing trails the child.
    mutating func scroll(by lines: Int, wheel: (column: Int, row: Int)?) -> Bool? {
        if let wheel,
            let bytes = machine.wheelReport(
                lines: lines, column: wheel.column, row: wheel.row)
        {
            return input(.bytes(bytes), bracketed: nil, idleOnly: false)
        }
        machine.scroll(by: lines)
        return nil
    }

    mutating func input(_ input: PrismInput, bracketed: Bool?, idleOnly: Bool) -> Bool {
        if let bracketed, bracketed != machine.bracketedPaste { return false }
        guard !idleOnly || machine.scrolledBack == 0 else { return false }
        let bytes = machine.encode(input)
        guard machine.phase == .running, let writer else { return false }
        guard writer.admit(bytes, idleOnly: idleOnly) else { return false }
        inBellBurst = false
        _ = machine.input(bytes)
        return true
    }

    mutating func receive(_ bytes: ArraySlice<UInt8>, origin: PrismOutput.Origin) -> [PrismRecord] {
        revision &+= 1
        var pending = bytes
        var records = [PrismRecord]()
        while let first = pending.first {
            // A run may cross PTY reads. Pass every byte to the decoder because
            // a BEL can also end a string without requesting a sound.
            if first != 7 { inBellBurst = false }
            let rest = pending.drop(while: { $0 != 7 }).drop(while: { $0 == 7 })
            let effects = machine.receive(pending[..<rest.startIndex])
            for effect in effects {
                if let record = record(effect, origin: origin) { records.append(record) }
            }
            pending = rest
        }
        return records
    }

    private mutating func record(_ effect: PrismEffect, origin: PrismOutput.Origin) -> PrismRecord?
    {
        if case .reply(let bytes) = effect {
            return writer?.admit(bytes) == true ? nil : .event(.refused)
        }
        if case .bell = effect {
            guard !inBellBurst else { return nil }
            inBellBurst = true
        }
        return PrismRecord(effect, origin: origin)
    }
}
