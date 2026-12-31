// swift-tools-version: 6.2
// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

let swiftSettings: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "MoonRabbit", platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MoonRabbit", path: "Sources/Policy", swiftSettings: swiftSettings),
        .testTarget(
            name: "MoonRabbitPolicyTests", dependencies: ["MoonRabbit"], path: "Tests/Policy",
            swiftSettings: swiftSettings),
    ])
