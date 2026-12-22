---
name: murmur
description: Control Murmur, the Mac app that shows a starling murmuration of particles and gathers it into an orb when Claude talks. Use when the user mentions Murmur, the flock, the birds, the dots, the orb, the shimmer or sparkle, the backdrop, or murmur-only mode, or asks to change how it looks, moves or reacts to a voice, to save or switch its presets, or to make it form a shape.
---

# Murmur

Use the `murmur` MCP tools. Murmur must be running: they talk to it at `http://127.0.0.1:7531/mcp`, on this Mac only. If they fail to connect, run `open -a Murmur`. If that finds no app, Murmur isn't installed; it's built from source with `make run` in a clone of https://github.com/pbonneville/murmur.

## Changing the look

1. Call `get_settings`. It lists every setting with its key, range, current value and what it does. Go by those descriptions rather than guessing keys.
2. Note the current values of whatever you're about to change, so you can put them back.
3. Change a few related settings with `set_settings` and say what changed. Changes show at once and are kept.
4. The user judges by eye, so make a clear change, ask how it looks, and adjust. For "a little", move about 10 to 15 percent of the range.

Good places to start:

| They say | Try |
|---|---|
| calmer, wilder | `chaos` (a dial that moves several sliders) |
| tighter, looser | `looseness` (also a dial) |
| slower, faster | `timeScale` (the flock only; the orb keeps up with the voice) |
| bigger flock, bigger orb | `roamRadius`, `orbRadius` and `orbMaxRadius` |
| more or less bounce when Claude talks | `voiceBounce`, `voiceCurve`, `voiceFall`, `voiceShape` |
| a different look while Claude Code works or waits | `workingLook` and `waitingLook` in `set_app_options`: a preset's name, "Built-in" or "No change" |
| more or less bounce when the user talks | `listenBounce` for how far, `listenSnap` for how quickly (needs `listenToMe` on in the app options) |
| holds the orb longer | `gatherHold`, then `gatherRelease` |
| bigger or smaller dots | `particleSize` for all of them, `flockDotSize` for the flock only (1 is the same as the orb's), `loudSizeBoost` for how much they grow when Claude is loud |
| sparkle | `shimmer`, with its color in `shimmerRed`, `shimmerGreen`, `shimmerBlue` |
| how the birds shy from the mouse | `mouseReaction` (0 is off) |
| looks alive while it's quiet | `breathing` for how deeply the flock and its backdrop swell and settle (0 is off), `breathingSpeed` in breaths a minute |
| the circle behind the dots | `backdropOpacity` (0 hides it), `backdropBlur` (frosted glass in murmur-only mode; needs a lower `backdropOpacity`), `backdropLiquid` (1 is poured paint with a shiny edge), `liquidThickness` (0 is a thin film, 1 normal, 2 thick), `puddleRandomness` (0 keeps the backdrop round), `puddleMotion` (0 holds the puddle still), `backdropPadding` (around the orb) and `flockPadding` (around the flock), and its color in `backdropRed`, `backdropGreen`, `backdropBlue` |

`chaos` and `looseness` overwrite the sliders they control, so set them first and fine-tune after.

## Presets

Presets hold every slider. `save_preset` replaces a preset of the same name, `delete_preset` can't be undone, and `apply_preset` and `reset_settings` drop unsaved changes. Use these only when the user asks, and check `list_presets` first: if `edited` is true, tell them there are unsaved changes before switching.

## The app itself

`get_app_options` and `set_app_options` cover the rest: murmur-only mode (just the flock, floating over other windows), the window's place, size and background, the tuning window, the size guides, which Claude app it listens to, and the microphone.

`test_speech` plays a 20 second passage out loud in the Mac's voice, and the orb reacts as it does to Claude, so the user can watch a change to the orb. It makes sound, so ask first.

`form_shape` makes the flock loosely form an SF Symbol such as `heart.fill`; `clear_shape` lets it go. Filled symbols read best.

## What Claude Code is doing

This plugin's hooks call `set_claude_state` on their own: the flock turns blue, tightens and breathes while Claude works, turns amber and nearly still while it waits for the user, and goes back to normal when it's done. `claudeHooks` in `get_app_options` says whether the hooks are installed, on and heard from. Don't call it yourself unless asked, for example to demonstrate it. If you do, finish with `done`, using the same `session`.
