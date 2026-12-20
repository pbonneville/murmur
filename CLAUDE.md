# Murmur

Notes for Claude working in this repo. The README covers what Murmur is and how to run it.

## Rules

- **Everything is controllable through MCP.** Every setting, toggle and view option, today's and any added later (the overlay or murmur-only mode, window modes, shapes, positions), must be readable and settable through Murmur's MCP server (`Sources/Murmur/MCPServer.swift`), not only through the UI. When you add a control, add it to the MCP tools in the same change. Tuning sliders go in `SettingsCatalog`, which the panel and MCP both read; app and view options go through `get_app_options` / `set_app_options`.
- **Developer aids stay out of the way.** Things like the size guides are off by default and aren't saved in presets. The size guides do show in murmur-only mode when switched on (Paul asked for that), where only the rings themselves catch the mouse so the rest still drags the window. They have a small toggle at the top right of the window (Paul wants it on the main screen), Command-G, an item in the bird icon's menu, and a checkbox in the tuning panel's Developer section.
- **Don't push** to the public repo unless Paul asks. Commit locally.
- **Before testing through MCP, save the current settings** (for example `get_settings` to a scratch file) so they can be restored. Don't switch, save or delete presets in tests unless asked.
- No em-dashes in anything written for Paul (docs, commits, UI text).

## Build

`make run` builds `build/Murmur.app`, signs it with the Apple Development certificate (keeps the Screen Recording permission across builds), and opens it.
