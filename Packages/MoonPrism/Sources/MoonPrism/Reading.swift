// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// The result of retaining one projection supplied by the host.
public enum ReadingCapture: Sendable {
    case retained(Reading)
    case unavailable
    case empty
    case exceedsLimit
}

/// A self-contained excerpt. Selection, search position and any route back to
/// the live session belong to the consumer.
public struct Reading: Sendable {
    public let text: String

    /// Preserve the sample's exact spelling or reject it whole. The limit counts
    /// UTF-8 content bytes, excluding storage overhead and the cost of projection.
    /// A nonpositive limit rejects every nonempty sample.
    public static func capture(_ sample: String?, byteLimit: Int) -> ReadingCapture {
        guard let sample else { return .unavailable }
        guard !sample.isEmpty else { return .empty }
        guard sample.utf8.count <= byteLimit else { return .exceedsLimit }
        return .retained(Reading(text: sample))
    }
}
