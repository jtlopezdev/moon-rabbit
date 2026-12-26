// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

/// A title can open or clear an attention episode. Preserve every sample,
/// including unknown jobs. Only clipboard requests need a live process watch.
enum PrismRecord: Sendable {
    case title(String, TerminalForegroundJob?)
    case status(String, TerminalForegroundJob?)
    case clipboard(String, PrismOutput.Origin)
    case event(Event)

    /// These effects do not depend on the sampled foreground job.
    enum Event: Sendable {
        case attention(PrismAttention.Boundary)
        case notification(Int, String)
        case kitty([UInt8])
        case bell
        case refused
    }

    init?(_ effect: PrismEffect, origin: PrismOutput.Origin) {
        switch effect {
        case .input, .reply: return nil
        case .bell: self = .event(.bell)
        case .reset: self = .event(.attention(.reset))
        case .title(let title): self = .title(title, origin.job)
        case .report(let packet): self.init(packet, origin: origin)
        }
    }

    init(_ report: PrismReport, origin: PrismOutput.Origin) {
        switch report {
        case .text(52, let text): self = .clipboard(text, origin)
        case .text(7501, let text): self = .status(text, origin.job)
        case .text(133, _): self = .event(.attention(.prompt))
        case .text(let code, let text): self = .event(.notification(code, text))
        case .kittyNotification(let bytes): self = .event(.kitty(bytes))
        }
    }

    var watch: PrismOutput.Origin? {
        if case .clipboard(_, let origin) = self { return origin }
        return nil
    }

    var cost: Int {
        switch self {
        case .title(let text, _), .status(let text, _), .clipboard(let text, _),
            .event(.notification(_, let text)):
            max(64, text.utf8.count)
        case .event(.kitty(let bytes)): max(64, bytes.count)
        case .event: 64
        }
    }
}

/// Storage batches bound retained cost and watches. The main actor can
/// yield part way through a batch without changing the order of delivery.
struct PrismOutputBuffer {
    private struct Batch {
        var watch: PrismOutput.Origin?
        var records: [PrismRecord]
        var cost: Int

        func accepts(_ record: PrismRecord) -> Bool {
            guard records.count < 256, record.cost <= batchLimit - cost else { return false }
            guard let watch, let next = record.watch else { return true }
            return watch === next
        }
    }

    enum Admission { case joined, schedule, wait, closed }

    static let batchLimit = 65_536
    private static let byteLimit = 1_048_576
    private static let batchCountLimit = 64
    private var batches = [Batch]()
    private var offset = 0
    private var byteCount = 0
    private var waiting = false
    private var closed = false
    private(set) var scheduled = false

    mutating func append(_ record: PrismRecord) -> Admission {
        guard !closed else { return .closed }
        let cost = record.cost
        precondition(cost <= Self.batchLimit)
        guard cost <= Self.byteLimit - byteCount else { return pause() }
        if let last = batches.indices.last, batches[last].accepts(record) {
            batches[last].watch = batches[last].watch ?? record.watch
            batches[last].records.append(record)
            batches[last].cost += cost
        } else {
            guard batches.count < Self.batchCountLimit else { return pause() }
            batches.append(Batch(watch: record.watch, records: [record], cost: cost))
        }
        byteCount += cost
        guard !scheduled else { return .joined }
        scheduled = true
        return .schedule
    }

    private mutating func pause() -> Admission {
        waiting = true
        return .wait
    }

    mutating func close() -> Bool {
        closed = true
        batches.removeAll()
        byteCount = 0
        defer { waiting = false }
        return waiting
    }

    // Keep the entire batch charged until its backing storage is released.
    // An empty read retires the one scheduled drain under the producer lock.
    mutating func take() -> (record: PrismRecord, wake: Bool)? {
        guard !batches.isEmpty else {
            scheduled = false
            return nil
        }
        let record = batches[0].records[offset]
        offset += 1
        guard offset == batches[0].records.count else { return (record, false) }
        byteCount -= batches.removeFirst().cost
        offset = 0
        defer { waiting = false }
        return (record, waiting)
    }
}
