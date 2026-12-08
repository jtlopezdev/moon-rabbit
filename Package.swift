// swift-tools-version: 6.2
// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import PackageDescription

let includesSwiftTermParser =
    ProcessInfo.processInfo.environment["MOON_RABBIT_SWIFTTERM_PARSER"] == "1"
let swiftSettings: [SwiftSetting] = [.treatAllWarnings(as: .error)]
let dependencies: [Package.Dependency]
let tests: Target

if includesSwiftTermParser {
    dependencies = [.package(path: ".build/Dependencies/SwiftTerm")]
    tests = .testTarget(
        name: "MoonRabbitSwiftTermParserTests",
        dependencies: ["MoonRabbit", .product(name: "SwiftTerm", package: "SwiftTerm")],
        path: "Tests/SwiftTermParser", swiftSettings: swiftSettings)
} else {
    dependencies = []
    tests = .testTarget(
        name: "MoonRabbitPolicyTests", dependencies: ["MoonRabbit"], path: "Tests/Policy",
        swiftSettings: swiftSettings)
}

let package = Package(
    name: "MoonRabbit", platforms: [.macOS(.v26)], dependencies: dependencies,
    targets: [
        .target(name: "MoonRabbit", path: "Sources/Policy", swiftSettings: swiftSettings),
        tests,
    ])
