// swift-tools-version: 6.0
// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import PackageDescription

let package = Package(
    name: "MoonPrism",
    products: [.library(name: "MoonPrism", targets: ["MoonPrism"])],
    targets: [
        .target(name: "MoonPrism"),
        .testTarget(name: "MoonPrismTests", dependencies: ["MoonPrism"]),
    ]
)
