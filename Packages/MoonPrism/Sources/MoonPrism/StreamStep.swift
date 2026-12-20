// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// An ordered observation. A reply describes bytes for the host to deliver.
public enum StreamEvent: Sendable, Equatable {
    case edit(Edit)
    case reply([UInt8])
}

public struct StreamStep: Sendable {
    public let state: StreamState
    public let events: [StreamEvent]

    /// The evidence a watch needs when following across this step.
    public var edits: [Edit] {
        events.compactMap { event in
            guard case .edit(let edit) = event else { return nil }
            return edit
        }
    }
}

struct ChunkPlan {
    var operations = [ScreenOperation]()
    var departures = RowDepartures()
    // Count preceding edits so two replies at the same cut retain their order.
    var replies = [(after: Int, bytes: [UInt8])]()

    func events(for edits: [Edit]) -> [StreamEvent] {
        var events = [StreamEvent]()
        events.reserveCapacity(edits.count + replies.count)
        var start = 0
        for reply in replies {
            events.append(contentsOf: edits[start..<reply.after].lazy.map(StreamEvent.edit))
            events.append(.reply(reply.bytes))
            start = reply.after
        }
        events.append(contentsOf: edits[start...].lazy.map(StreamEvent.edit))
        return events
    }
}

// Every removal needs an ordered slot at commit. Only the last historyLimit
// automatic scrolls can survive this feed, so drop earlier masks immediately.
struct RowDepartures {
    private(set) var slots = [RowShape?]()
    private var first = 0
    private var kept = 0

    mutating func append(_ shape: RowShape?, limit: Int) {
        slots.append(shape)
        guard shape != nil else { return }
        kept += 1
        if kept > limit {
            while slots[first] == nil { first += 1 }
            slots[first] = nil
            first += 1
            kept -= 1
        }
    }
}
