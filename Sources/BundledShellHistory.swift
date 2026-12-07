// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

extension ShellHistoryIntegration {
    static func bundled(in bundle: Bundle = .main) -> Self {
        let zsh = "ShellIntegration/zsh"
        let bootstrap = bundle.url(forResource: ".zshenv", withExtension: nil, subdirectory: zsh)
        let hook = bundle.url(forResource: "history", withExtension: "zsh", subdirectory: zsh)
        return Self(
            zshStartupDirectory: hook.flatMap { _ in bootstrap?.deletingLastPathComponent().path })
    }
}
