# Murmur

Notes for Claude working in this repo. The README covers what Murmur is in more depth.

## Setting up a fresh clone

If someone has just cloned this repo and wants to try Murmur, this is everything:

1. **Check the tools.** macOS 15 or later, and Swift 6 from Xcode 16+ or the Command Line Tools: `swift --version`. If `swift` is missing, have them run `xcode-select --install` (it opens a system dialog they must click through). No other dependencies, no package installs.
2. **Build and run:** `make run` from the repo root. It builds with SwiftPM, wraps the binary in `build/Murmur.app`, signs it and opens it.
3. **Signing needs nothing from them.** `scripts/build.sh` uses the first "Apple Development" certificate in the keychain, else signs ad-hoc (`-`). Ad-hoc works; macOS just asks for Screen Recording permission again after each rebuild. Don't set up Developer ID signing or notarization: Murmur is built from source, not distributed.
4. **Screen Recording permission (they must do this, you can't):** on first launch macOS asks. They allow Murmur in System Settings, Privacy & Security, Screen & System Audio Recording, then click Relaunch Murmur in the app. Murmur hears only Claude Desktop and Claude Duet.
5. **Connect Claude to Murmur.** While Murmur runs it serves MCP at `http://127.0.0.1:7531/mcp`, on this Mac only.
   - Claude Code in this repo: `.mcp.json` already registers it; restart `claude` here and approve the `murmur` server. Elsewhere: `claude mcp add --transport http murmur http://127.0.0.1:7531/mcp`.
   - Claude Desktop: run `scripts/make-extension.sh`, then have them double-click `build/Murmur.mcpb` to install the extension.
6. **Play.** With the tools connected, `get_settings` and `get_app_options` show what can be changed; `set_settings`, presets, `form_shape` (an SF Symbol name) and `set_app_options` change it live.

If the build fails, read the first compiler error rather than guessing; the usual cause is a Swift older than 6 (update Xcode or the Command Line Tools).

## Rules

- **Everything is controllable through MCP.** Every setting, toggle and view option, today's and any added later (the overlay or murmur-only mode, window modes, shapes, positions), must be readable and settable through Murmur's MCP server (`Sources/Murmur/MCPServer.swift`), not only through the UI. When you add a control, add it to the MCP tools in the same change. Tuning sliders go in `SettingsCatalog`, which the panel and MCP both read; app and view options go through `get_app_options` / `set_app_options`.
- **Developer aids stay out of the way.** Things like the size guides are off by default and aren't saved in presets. The size guides do show in murmur-only mode when switched on (Paul asked for that), where only the rings themselves catch the mouse so the rest still drags the window. They have a small toggle at the top right of the window (Paul wants it on the main screen), Command-G, an item in the menu bar icon's menu, and a checkbox in the tuning window's Developer tab.
- **The Claude Code plugin is in `plugin/`** (a skill, the MCP connection and state hooks), listed by `.claude-plugin/marketplace.json`. When you add or rename MCP tools or settings the skill mentions, update `plugin/skills/murmur/SKILL.md`, and raise `version` in `plugin/.claude-plugin/plugin.json` whenever the plugin changes, or installed copies won't update.
- **Don't push** to the public repo unless Paul asks. Commit locally.
- **Before testing through MCP, save the current settings** (for example `get_settings` to a scratch file) so they can be restored. Don't switch, save or delete presets in tests unless asked.
- No em-dashes in anything written for Paul (docs, commits, UI text).

## Build

`make run` builds `build/Murmur.app`, signs it with the Apple Development certificate (keeps the Screen Recording permission across builds), and opens it.
