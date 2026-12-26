#!/bin/sh
# SPDX-FileCopyrightText: 2026 Tsukumo contributors
# SPDX-License-Identifier: GPL-3.0-only
#
# Build phase of the app: packs WidgetConnector and its manifest as Tsukumo.mcpb, the
# extension the Claude app installs (github.com/modelcontextprotocol/mcpb, MANIFEST.md).
set -eu

OUT="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/Tsukumo.mcpb"
WORK="$TARGET_TEMP_DIR/extension"
rm -rf "$WORK" "$OUT"
mkdir -p "$WORK/server" "$(dirname "$OUT")"
cp "$BUILT_PRODUCTS_DIR/WidgetConnector" "$WORK/server/"
cp "$SRCROOT/../Helpers/WidgetConnector/manifest.json" "$WORK/"
(cd "$WORK" && /usr/bin/zip -q -r -X "$OUT" manifest.json server)
