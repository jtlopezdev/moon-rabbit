// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

/// Every input, resize and output step has one linearization point. No call
/// to AppKit, waiting for space or submission to the PTY inside this lock.
struct PrismState {
    var machine: LiveSession
    var writer: PrismWriter?
    var revision: UInt64 = 0

    mutating func input(_ input: PrismInput, bracketed: Bool?, idleOnly: Bool) -> Bool {
        if let bracketed, bracketed != machine.bracketedPaste { return false }
        guard !idleOnly || machine.scrolledBack == 0 else { return false }
        let bytes = input.encoded(application: machine.applicationCursor)
        guard machine.phase == .running, let writer else { return false }
        guard writer.admit(bytes, idleOnly: idleOnly) else { return false }
        _ = machine.input(bytes)
        return true
    }

    mutating func receive(_ bytes: ArraySlice<UInt8>, origin: PrismOutput.Origin) -> [PrismRecord] {
        revision &+= 1
        var rang = false
        return machine.receive(bytes).compactMap { effect in
            if case .bell = effect {
                guard !rang else { return nil }
                rang = true
            }
            return hostEffect(effect, origin: origin)
        }
    }

    private func hostEffect(_ effect: LiveEffect, origin: PrismOutput.Origin) -> PrismRecord? {
        switch effect {
        case .input: nil
        case .reply(let bytes): writer?.admit(bytes) == true ? nil : .event(.refused)
        case .bell: .event(.bell)
        case .title(let title): .title(title, origin.job)
        case .report(let packet): PrismRecord(packet, origin: origin)
        }
    }
}

typealias PrismReport = LiveReport
