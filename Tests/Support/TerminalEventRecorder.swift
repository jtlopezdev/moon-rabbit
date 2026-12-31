// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension PrismSession {
    var programStatuses: [ProgramStatus] { attention.statuses }
}

extension PrismTerminalView {
    // The parser can finish while the main actor is still holding back the draw.
    var parsedText: String { session.sampleForFind().0.export() }
}

@MainActor
final class TerminalEventRecorder {
    enum Event: Equatable {
        case title(String)
        case attention(Bool)
        case directory
    }

    var events = [Event]()
    private(set) var results = [UInt64]()
    private(set) var bells = 0

    init(_ session: PrismSession) {
        let receive = session.onEvent
        session.onEvent = { [weak self, weak session] event in
            switch event {
            case .titleChanged(let title): self?.events.append(.title(title))
            case .programStatusesChanged:
                let needsInput = session?.programStatuses.contains(where: \.needsInput) == true
                self?.events.append(.attention(needsInput))
                if let result = session?.attentionEpisodes[.resultReady] {
                    self?.results.append(result)
                }
            case .directoryReported: self?.events.append(.directory)
            default: break
            }
            receive?(event)
        }
        session.sound = { [weak self] in self?.bells += 1 }
    }
}
