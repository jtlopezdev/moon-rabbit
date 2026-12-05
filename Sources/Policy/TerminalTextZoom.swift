// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalTextZoom: Sendable {
    static let defaultSize = 13
    private static let sizeRange = 9...32

    case increase
    case decrease
    case reset

    func size(after current: Int) -> Int {
        switch self {
        case .increase: min(current + 1, Self.sizeRange.upperBound)
        case .decrease: max(current - 1, Self.sizeRange.lowerBound)
        case .reset: Self.defaultSize
        }
    }
}
