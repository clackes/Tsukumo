// swift-tools-version: 6.2
// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import PackageDescription

let package = Package(
  name: "Core",
  platforms: [.macOS(.v26)],
  products: [
    .library(name: "ModuleKit", targets: ["ModuleKit"]),
    .library(name: "MediaKit", targets: ["MediaKit"]),
  ],
  targets: [
    .target(name: "ModuleKit"),
    // The system's Now Playing, shared by the modules that show it (DESIGN.md §2.1).
    .target(name: "MediaKit", dependencies: ["ModuleKit"]),
    .testTarget(name: "ModuleKitTests", dependencies: ["ModuleKit"]),
    .testTarget(name: "MediaKitTests", dependencies: ["MediaKit"]),
  ],
  swiftLanguageModes: [.v6]
)
