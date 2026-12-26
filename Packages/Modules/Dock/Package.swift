// swift-tools-version: 6.2
// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import PackageDescription

let package = Package(
  name: "Dock",
  platforms: [.macOS(.v26)],
  products: [
    .library(name: "Dock", targets: ["Dock"]),
    // Foundation and system frameworks only: also linked by the DockGuard helper (Helpers/DockGuard).
    .library(name: "DockSystem", targets: ["DockSystem"]),
  ],
  dependencies: [
    .package(path: "../../Core"),
    .package(path: "../../DesignSystem"),
    .package(path: "../../Bridges"),
  ],
  targets: [
    .target(name: "DockSystem"),
    .target(
      name: "Dock",
      dependencies: [
        "DockSystem",
        .product(name: "ModuleKit", package: "Core"),
        .product(name: "MediaKit", package: "Core"),
        .product(name: "DesignSystem", package: "DesignSystem"),
        .product(name: "PrivateBridges", package: "Bridges"),
      ]
    ),
    .testTarget(
      name: "DockTests",
      dependencies: ["Dock", "DockSystem", .product(name: "MediaKit", package: "Core")]),
  ],
  swiftLanguageModes: [.v6]
)
