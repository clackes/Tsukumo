// swift-tools-version: 6.2
// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import PackageDescription

let package = Package(
  name: "Islands",
  platforms: [.macOS(.v26)],
  products: [
    .library(name: "Islands", targets: ["Islands"]),
    // Without UI: also linked by Helpers/WidgetScripts and Helpers/WidgetConnector.
    .library(name: "MadeWidgets", targets: ["MadeWidgets"]),
    .library(name: "WidgetScripts", targets: ["WidgetScripts"]),
  ],
  dependencies: [
    .package(path: "../../Core"),
    .package(path: "../../DesignSystem"),
  ],
  targets: [
    // Widgets made by Claude (DESIGN.md §2.1.14): their format and the connector.
    .target(name: "MadeWidgets"),
    // The closed JavaScript engine that runs them, never linked by the app.
    .target(name: "WidgetScripts", dependencies: ["MadeWidgets"]),
    .target(
      name: "Islands",
      dependencies: [
        "MadeWidgets",
        .product(name: "ModuleKit", package: "Core"),
        .product(name: "MediaKit", package: "Core"),
        .product(name: "DesignSystem", package: "DesignSystem"),
      ]
    ),
    .testTarget(name: "IslandsTests", dependencies: ["Islands", "MadeWidgets", "WidgetScripts"]),
  ],
  swiftLanguageModes: [.v6]
)
