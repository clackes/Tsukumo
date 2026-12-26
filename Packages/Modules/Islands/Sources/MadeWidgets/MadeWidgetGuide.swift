// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What Claude reads to make a widget: the tools and the format.
enum MadeWidgetGuide {
  static let summary = """
    Makes widgets for Tsukumo, the user's Mac app: they show in its edge islands, notch and dock. When the user asks \
    for a widget on their island, call make_widget. To change one, call get_widget first and keep its id.
    """

  static let format = """
    Makes a widget, or changes the one with the same id, and shows the user a preview to add. Tsukumo checks it in \
    every size first; if something is wrong you get the list and a picture: fix it and call again.

    `script` is plain JavaScript that defines `const widget`:

    const widget = {
      start: { glasses: 0, day: "" },            // the first state; optional
      sample: { weather: { t: 6 } },             // example data for the preview; needed with requests
      requests(w) { return { weather: "https://api.example.com/now?city=1" }; },  // https GET, JSON or text; at most 4
      press(action, w) { w.state.glasses += 1; return { state: w.state }; },      // after a button or a toggle
      draw(w) { return { column: [ { text: "Hi", style: "title" } ] }; }          // required, returns pieces
    };

    `w` has: size {columns, rows}; state; data, by the names in requests (missing until read, so handle that); failed, \
    the names that could not be read; now (milliseconds); language ("it"); preview (true in the preview). new Date() \
    and Intl work. There is no page, no fetch, no timers, no files. Each call starts afresh: keep things only in state \
    (at most 16 KB), which only press() changes. A call has 2 seconds.

    To count per day, save the day in state and start from zero in draw() and press() when it is not today's.

    Pieces, each an object with exactly one of these keys, plus its options:
    - row: [pieces], gap, align (start, center, end). column: the same.
    - text: "…", style (body 12pt, title 15pt, big 30pt, caption 10pt), color, lines (1 to 8, default 1)
    - symbol: an SF Symbol name, style, color
    - gauge: 0 to 1 (a 36pt ring), label (up to about 5 letters inside it), color
    - bar: 0 to 1, color. chart: [1 to 60 numbers], kind (bars, line), color
    - shape: circle, square or capsule, size, color
    - button: "Title", symbol, press: "name", color. A symbol alone: button: "", symbol: "plus"
    - toggle: true or false, label, press: "name", color
    - link: "Title", url (https)
    - spacer: true, divider: true
    color is primary, secondary, tint or "#RRGGBB". The background is always dark: use light colors.

    Tsukumo draws the symbol and name at the top, so do not repeat them. The room left for the pieces, in points: \
    1x1 56 by 38, 2x1 140 by 38, 2x2 140 by 122, 4x2 308 by 122. Draw less in the small sizes. The edge islands take \
    1x1, 2x1 and 2x2; the dock takes 1x1 and 2x1; 4x2 is for the notch. Prefer 2x1 and 2x2.

    A widget reaches only the `hosts` it names, and the user allows them one widget at a time; never put keys or \
    personal data in an address without asking. A button can run one of the user's Apple Shortcuts if `shortcuts` \
    names it: press() returns { state, shortcut: "Name" }. Write names and texts in the user's language.
    """

  static let tools: JSONValue = [
    [
      "name": "make_widget", "title": "Make a widget", "description": .string(format),
      "inputSchema": [
        "type": "object", "additionalProperties": false, "required": ["id", "name", "symbol", "sizes", "script"],
        "properties": [
          "id": ["type": "string", "description": "Lowercase words with hyphens. The same id changes that widget."],
          "name": ["type": "string", "description": "Shown on the widget. Short: one or two words."],
          "symbol": ["type": "string", "description": "An SF Symbol, such as drop.fill."],
          "tint": ["type": "string", "description": "Its color, #RRGGBB. A light one: the background is dark."],
          "sizes": [
            "type": "array", "description": "Columns by rows, the default first.",
            "items": ["type": "string", "enum": .array(MadeWidget.allowedSizes.map(JSONValue.string))],
          ],
          "refreshMinutes": [
            "type": "number", "description": "While on screen: 5 to 1440, at least 15 with hosts. Default 60.",
          ],
          "hosts": [
            "type": "array", "items": ["type": "string"],
            "description": "Web hosts it reads, such as api.open-meteo.com.",
          ],
          "shortcuts": [
            "type": "array", "items": ["type": "string"], "description": "Names of Apple Shortcuts its buttons run.",
          ],
          "script": ["type": "string", "description": "The JavaScript described above."],
          "place": [
            "type": "string", "enum": ["right", "left"],
            "description": "The edge island the user asked for, if they said.",
          ],
        ],
      ],
      "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false],
    ],
    [
      "name": "list_widgets", "title": "List the widgets made by Claude",
      "description": "The widgets Claude made for the user, and those waiting for their Add.",
      "inputSchema": ["type": "object", "additionalProperties": false],
      "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ],
    [
      "name": "get_widget", "title": "Read a widget",
      "description":
        "One of those widgets with its script, to change it. The user removes widgets in Tsukumo's settings.",
      "inputSchema": [
        "type": "object", "additionalProperties": false, "required": ["id"], "properties": ["id": ["type": "string"]],
      ],
      "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ],
  ]
}
