// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

/// Every input, resize and output step has one linearization point. No call
/// to AppKit, waiting for space or submission to the PTY inside this lock.
struct PrismState {
    private var continuation: PrismMachine
    private(set) var mutation: UInt64 = 0
    var writer: PrismWriter?
    var inBellBurst = false
    var revision: UInt64 = 0

    init(machine: PrismMachine, writer: PrismWriter? = nil) {
        continuation = machine
        self.writer = writer
    }

    // A paint advances revision. Find must also see every terminal mutation,
    // even a nonprinting byte. Yield in place to avoid copying the pages.
    var machine: PrismMachine {
        _read { yield continuation }
        _modify {
            mutation &+= 1
            yield &continuation
        }
    }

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

    enum WheelResult { case local, admitted, refused }

    // Fractional travel belongs to the continuation but cannot invalidate a
    // Find sample. Commit only completed lines through the tracked machine.
    mutating func wheel(_ sample: PrismWheelSample) -> WheelResult? {
        switch continuation.consumeWheel(sample) {
        case nil: return nil
        case .scroll(let lines):
            machine.scroll(by: lines)
            return .local
        case .report(let bytes):
            return input(.bytes(bytes), bracketed: nil, idleOnly: false) ? .admitted : .refused
        }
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
