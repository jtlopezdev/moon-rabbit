// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// One observation at the engine boundary. Output comes from the child.
/// Input is a request and a separate host admission decision. Neither implies echo.
public enum LiveObservation: Equatable, Sendable {
    case output([UInt8])
    case input([UInt8], admitted: Bool)
    case key(LiveKey, modifiers: LiveKey.Modifiers = [], admitted: Bool)
    /// Signed whole lines (positive up) at a zero-based cell. Admission
    /// applies only if the current session proposes a mouse report.
    case wheel(lines: Int, column: Int, row: Int, admitted: Bool)
    /// One observed sample, including zero-distance phase transitions.
    case trackpad(LiveWheelSample, admitted: Bool)
    case resize(LiveSize)
    /// Always move the local viewport, even when mouse reporting is active.
    case scroll(by: Int)
    case clearHistory

    public static func input(_ request: LiveInput, admitted: Bool) -> Self {
        switch request {
        case .bytes(let bytes): .input(bytes, admitted: admitted)
        case .key(let key, let modifiers): .key(key, modifiers: modifiers, admitted: admitted)
        }
    }
}

public struct LiveReplay: Sendable {
    public let state: LiveSession
    /// One ordered group per observation, including empty groups. These are
    /// proposals even if the host declined input. Replay performs no I/O.
    public let effects: [[LiveEffect]]
}

extension LiveSession {
    /// Run a synthetic continuation without changing this session. Supply
    /// lifecycle boundaries with start, end and close on the chosen branch.
    public func replay(_ observations: [LiveObservation]) -> LiveReplay {
        var branch = self
        let effects = observations.map { branch.apply($0) }
        return LiveReplay(state: branch, effects: effects)
    }

    private mutating func apply(_ observation: LiveObservation) -> [LiveEffect] {
        switch observation {
        case .output(let bytes):
            return receive(bytes[...])
        case .input, .key, .wheel, .trackpad:
            return proposeInput(observation)
        case .resize(let size):
            _ = resize(size)
        case .scroll(let lines):
            scroll(by: lines)
        case .clearHistory:
            clearHistory()
        }
        return []
    }

    private mutating func proposeInput(_ observation: LiveObservation) -> [LiveEffect] {
        let proposal: LiveEffect?
        switch observation {
        case .input(let bytes, let admitted):
            proposal = input(bytes, admitted: admitted)
        case .key(let key, let modifiers, let admitted):
            proposal = input(encode(.key(key, modifiers: modifiers)), admitted: admitted)
        case .wheel(let lines, let column, let row, let admitted):
            let sample = LiveWheelSample(lines: lines, column: column, row: row)
            proposal = applyWheel(sample, admitted: admitted)
        case .trackpad(let sample, let admitted):
            proposal = applyWheel(sample, admitted: admitted)
        default: return []
        }
        return proposal.map { [$0] } ?? []
    }

    private mutating func applyWheel(_ sample: LiveWheelSample, admitted: Bool) -> LiveEffect? {
        switch consumeWheel(sample) {
        case .report(let bytes): return input(bytes, admitted: admitted)
        case .scroll(let lines): scroll(by: lines)
        case nil: break
        }
        return nil
    }
}
