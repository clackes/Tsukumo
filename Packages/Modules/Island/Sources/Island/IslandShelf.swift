// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

// The shelf's model (`ShelfItem`, `Shelf`, `AirDropStatus`, `AirDropSession`) lives in
// ModuleKit (FileShelf.swift), shared with the edge islands' Tray.

/// The file drag detector now lives in `ModuleKit` (`FileDragMonitor`), shared
/// with the edge islands.
typealias ShelfDragMonitor = FileDragMonitor
