# Murmur

A small native macOS app that visualizes Claude's voice: a flock of particles that gathers into a glowing orb while Claude speaks and drifts like a starling murmuration when it's quiet. Built for video journaling.

Status: step 3 of the roadmap (the particle flock), plus the settings half of step 6 (MCP control of every setting and preset). Shapes and the overlay window come next.

It captures audio from **Claude Duet, Claude Desktop, or both** (picker at the top of the window, default Both) using ScreenCaptureKit (`SCStream` with `capturesAudio`). With Both, the two apps' audio is mixed, so it reacts to whichever one is speaking. No other app's audio is captured, and no virtual audio device is needed.

| Source | Bundle ID prefix |
|---|---|
| Claude Duet | `com.anthropic.aibo` |
| Claude Desktop | `com.anthropic.claudefordesktop` (includes its Electron helper processes, where its audio plays) |

## Build and run from source

Murmur is meant to be cloned, built and played with, by you and by Claude. There's no prebuilt download.

**You need:** a Mac on macOS 15 or later, and either Xcode 16 or later or just Apple's Command Line Tools (`xcode-select --install`). No other dependencies.

```bash
git clone https://github.com/pbonneville/murmur.git
cd murmur
make run
```

`make run` builds a release binary with SwiftPM, wraps it in `build/Murmur.app`, signs it, and opens it. `make build` builds without opening; `make clean` starts over. `scripts/make-icon.sh` redraws the app icon from the same drawing as the menu bar icon (`OrbMark.swift`).

**Signing is automatic and needs no Apple account.** The build uses the first "Apple Development" certificate in your keychain if you have one, and otherwise signs ad-hoc. Both run fine on your own Mac. The only difference: with ad-hoc signing, macOS asks for the Screen Recording permission again after every rebuild, because the signature changes each time. To make the permission stick, create a free Apple Development certificate (Xcode, Settings, Accounts, your Apple ID, Manage Certificates, +, Apple Development), or pick an identity with `SIGN_IDENTITY="…" make run`.

### First launch: Screen Recording permission

macOS treats app audio capture as screen recording, so the first launch shows a system prompt.

1. Allow it, or open **System Settings → Privacy & Security → Screen & System Audio Recording** and turn on **Murmur**.
2. Click **Relaunch Murmur** in the app window. macOS only applies the grant after a relaunch.

If permission is off, the window explains this and offers buttons to open Settings and relaunch.

## Layout

| File | Role |
|---|---|
| `AppAudioCapture.swift` | `SCStream` filtered to the selected apps; computes RMS per audio buffer |
| `LevelMeter.swift` | Converts RMS to dB, maps it to 0...1, and smooths it with time-based attack and release. Thread-safe; any renderer reads `level()` every frame |
| `CaptureController.swift` | Sources and selection, permission, finding the apps, rebuilding the stream when one launches or quits |
| `FlockSimulation.swift` | 3D starling flock blended with a spring to each particle's home on the orb. Each bird follows its 7 or so nearest neighbors (topological, like real starlings) and a shared heading; the flock is one flattened body that banks into its turns, morphs its outline, and carries turn waves, density waves and slow circulating streams across it. Uniform grid for neighbor lookup; about 1.5 ms per frame for 1,200 particles |
| `FlockView.swift` | Steps the simulation each frame and draws it with SwiftUI Canvas (perspective, depth-banded brightness, additive glow) |
| `FlockTuning.swift` | Every flock knob in one struct, saved between launches |
| `TuningPanel.swift` | Live sliders for every knob, one tab per section, plus Reset |
| `TuningWindow.swift` | The floating window that holds them (slider button at the top right of the main window, or Command-T) |
| `MeterView.swift` | Window content: source picker, the flock, a small 0-100 readout, and status and permission messages |
| `OrbScene.swift` | Not used yet. Commands (`moveTo`, `become`, `backToOrb`) and the orb's target position and shape, for steps 5 and 6 |
| `ClaudeActivity.swift` | What Claude Code is doing (thinking, waiting), and the temporary look for it |
| `OrbMark.swift` | The orb mark: the menu bar icon and the app icon |
| `WindowBackground.swift` | The window's frosted glass or solid background, and its color |
| `LiquidDisc.swift` | The backdrop as poured paint with a shiny edge, drawn with Metal (compiled when Murmur runs) |
| `Puddle.swift` | The backdrop's outline: a circle, or (if turned on) a new random puddle each time it's a flock |
| `PointerLocator.swift` | Where the mouse pointer is over the flock, so the birds can dart aside |
| `TestSpeech.swift` | The Developer tab's test speech: speaks a passage and drives the orb with it |
| `main.swift` | AppKit app delegate that owns the window |

Loudness tuning (`floorDB`, `ceilingDB`, `attack`, `release`) is in `LevelMeter.Tuning`.

## Roadmap

1. ✅ Capture Claude Duet's and/or Claude Desktop's audio and show its loudness
2. ✅ One glowing dot that grows with the voice
3. ✅ Particle cloud that swirls and brightens on speech. When it's quiet, the particles settle into a starling murmuration: flocking (separation, alignment, cohesion) so they flow as one shifting shape. Simulated on the CPU and drawn with SwiftUI Canvas for now; Metal is the upgrade path if we want many more particles.
4. Murmur-only mode (done): the orb button at the top right of the window turns the window into just the flock, borderless and see-through, floating above other windows (drag it by the flock, Esc or right-click to come back; also `murmurOnly` in `set_app_options`). Still to come: click-through, an optional full-screen overlay, a menu bar app with no Dock icon, and a green background mode for OBS
5. Shapes. Each particle has a "home" position. By default the homes sit on a sphere (the orb). The orb can move anywhere on the screen, and its particles flow (not snap) into a 3D shape such as a pointing finger, an arrow, or a dog, sampled from a 3D model, then flow back to the orb. Started: the flock can loosely form an SF Symbol (MCP `form_shape` with a name like `heart.fill`, and `clear_shape`), held as crisply as the Shape pull slider says while the birds keep moving; when Claude talks they still gather into the orb. SVG outlines and 3D models come next.
6. A small local MCP server inside the app, so Claude can call it mid-conversation: "move to the top right", "become a pointer aimed at X", "back to orb". It also controls every tuning setting: read and set any slider, and list, apply, save and delete presets.
7. Exploration, later: color and waves that follow emotion. Murmur would read the tone of Claude's voice, or tag the transcript with a small fast model (excited, careful, unsure), and drift the orb's color and waves that way on its own. MCP stays for deliberate changes. Nothing built yet.

The idea: the orb goes to a part of the screen and turns into a shape to point something out. The rest of the time it's just the orb.

### How the pieces fit

```
MCP tool call (6) ──▶ OrbCommand ──▶ OrbScene ──▶ renderer (2, 3, 5)
                                                     ▲
                                LevelMeter.level() ──┘
```

- **The renderer reads two inputs every frame:** loudness from `LevelMeter` and the target position and shape from `OrbScene`. It animates toward the target. Whatever sends commands never touches particles.
- **Moving the orb (5)** happens inside a full-screen, click-through overlay (4), not by dragging a small window around. That keeps movement smooth and lets the orb reach any spot.
- **The murmuration is the resting state.** Each frame, a particle's motion blends two pulls: flocking (separation, alignment, cohesion, kept loosely around the orb's position) and a spring toward its "home" point. When it's quiet, flocking dominates and the particles murmurate. When Claude talks, the flock gathers into the round orb: loudness turns up the spring toward the sphere homes, along with glow and swirl. When it goes quiet, the spring relaxes and the flock releases back into the murmuration. A shape (5) also turns up the spring, toward that shape's homes instead; releasing it lets the flock drift back into the murmuration.
- **This blend will need a lot of tuning by eye.** The plan for step 3 is to keep every knob in one place (a tuning struct like `LevelMeter.Tuning`): how strongly loudness pulls toward the orb, how fast it gathers and releases, the flocking weights (separation, alignment, cohesion), flock speed and how far it roams, glow, and swirl. Changing a knob should change the look without touching the simulation code, and a debug panel with live sliders is worth adding early.
- **Shapes (5)** are point sets: a sphere for the orb, and points sampled from the surface of a 3D model (USDZ or OBJ, loaded with ModelIO) for the others. Particle `i` keeps its index across shapes, so a morph is just each particle easing from its old home to its new one, with the voice still adding swirl and glow on top.
- **The MCP server (6)** runs in the app on `127.0.0.1` over Streamable HTTP and maps each tool to an `OrbCommand`. Aiming "at X" needs a screen point, so the first version takes coordinates or named anchors. Pointing at a named window or UI element can come later. Settings tools (`get_settings`, `set_settings` with any subset of slider values, and preset list/apply/save/delete) go through `FlockSettings`, so changes show live in the tuning panel and persist like manual ones.
- **Open question for 6:** whether Claude Duet can connect to a local MCP server. Claude Code and Claude Desktop can. To check before building step 6.

## Talking to Murmur from Claude (MCP)

While Murmur is running it serves MCP at `http://127.0.0.1:7531/mcp` (localhost only; set another port with `defaults write com.paulbonneville.Murmur mcpPort -int <port>`). Tools: `get_settings`, `set_settings`, `reset_settings`, `list_presets`, `apply_preset`, `save_preset`, `revert_preset`, `delete_preset`, `get_app_options`, `set_app_options` (which Claude app to follow, the window's background, the tuning window and its open tab, the size guides), `show_size_guides`, `set_claude_state`, and `test_speech`. Changes show live and are saved. Every setting and option in the app is controllable this way; new ones must be too.

- **Claude Code:** this repo's `.mcp.json` registers it. Start `claude` in the repo folder and approve the `murmur` server when asked. From anywhere else: `claude mcp add --transport http murmur http://127.0.0.1:7531/mcp`.
- **Claude Code, everywhere, with the plugin:** `/plugin install murmur --marketplace pbonneville/murmur` adds the connection, a skill that knows how to tune Murmur, and hooks that show what Claude Code is doing (see below). To try it from a clone without installing: `claude --plugin-dir ./plugin`.
- **Claude Desktop:** run `scripts/make-extension.sh`, then double-click `build/Murmur.mcpb` (or drag it onto Claude Desktop's Settings, Extensions). It's a small bridge in `extension/` with no dependencies that forwards to the endpoint above, stays on this Mac, and opens Murmur in the background if it isn't running. No config files to edit.
- **Any other MCP client:** connect to `http://127.0.0.1:7531/mcp` over Streamable HTTP.
- Moving the orb and shapes (steps 4 and 5) will be added as tools when those steps land.

### Seeing what Claude Code is doing

With the plugin on, Murmur shows Claude Code's state as a temporary look over your settings:

| Claude Code is | Murmur |
|---|---|
| Thinking or using tools | turns blue, tightens, churns faster and breathes |
| Waiting for you (a permission or a question) | turns amber and goes nearly still |
| Done | drifts back to normal |

The Flock tab of the tuning window shows whether the hooks are installed and heard from, which state is showing now, and a menu for each to show one of your presets instead of the look above, or no change at all (`workingLook` and `waitingLook` in `set_app_options`). The flock blends into the preset and back. The orb and the number of dots stay as you set them.

When Claude talks, the orb takes over as usual. With several sessions open, one that's waiting for you shows first. A wait ends only when the thing you were asked about is settled, not when another tool finishes alongside it. The hooks send only the state, the session's and subagent's ids and the tool's name, only to Murmur on this Mac, and do nothing when Murmur isn't running. A state that's never cleared times out: 5 minutes for thinking, 30 for waiting. The tool behind it is `set_claude_state`.

## Credits

Made by [Paul Bonneville](https://paulbonneville.com) for a video journal.

## License

MIT. See [LICENSE](LICENSE).

Murmur is an independent project and is not affiliated with or endorsed by Anthropic. Claude is a trademark of Anthropic.
