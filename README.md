# Undercover

**Take the clothes off a body and pass for one of them.**

A single-player mod for GTA VI on PC.

<!-- Screenshots go here -->

> **Work in progress.** It is playable, but some things are not solved yet. See [Still to fix](#still-to-fix).

Knock someone out, or worse, and use the **TAKE CLOTHES** prompt. Their colleagues take you for one of their own, and their places open up to you. As long as you do not get too close.

## Features

- Works with police, gangs, security, medics, firefighters, builders, the military and shop staff.
- They know each other: stay too close for too long and suspicion rises, on the game's own detection gauge. Leaders notice sooner and from farther away.
- Running, crouching or drawing a weapon makes it worse. Walking and staying behind them helps.
- Someone is looking? Stop, and **BLEND IN** gives you something to do that fits the outfit.
- If your cover is blown, that outfit is burned. Your own clothes stay where you left them.
- No text on screen, and nothing happens during missions.

## Requirements

- GTA VI **1.0.2.1**. Other versions are not supported.
- [VISE](https://github.com/letilav0/VISE). Developed with a lightly modified 0.9.5, and not tested yet with the standard version.
- Linux with **PengVIn**.

## Install

### Linux (PengVIn)

1. Download `undercover-0.3.42-pengvin.zip` from the **Releases** page.
2. Extract the `undercover` folder into PengVIn's `mods` folder, usually `~/.local/share/PengVIn/mods`.
3. Turn on VISE and Undercover in PengVIn, then restart the game.

### Windows

Not supported for now. Part of this mod is a native Linux module, and it would need a Windows version of that module.

## Settings

Settings are at the top of the scripts. The names and comments in the code are in French.

- `undercover/scripts/infiltration.luau`: Distances, how fast suspicion rises and falls, and what makes it worse.

## Still to fix

- The game's wardrobe wheel still shows your usual outfit as the current one while you are disguised.
- A bag taken with the clothes cannot always be removed.
- Hats and glasses are not taken.

If you solve one of these, a pull request is very welcome.

## Known limits

- Only clothes from someone of the same sex as your character.

## Build from source

`./build.sh` compiles the small native module with any C compiler and puts the archives in `dist/`.

## Make it yours

Fork it, take it apart, fix what bothers you, or use it as the starting point for your own mod. You do not need to ask. The licence only asks that you keep the credits and share your version's source under the same terms.

## Credits

- [GTA VI Landmarks Data](https://gtadb.org) by gtadb.org and contributors (CC BY 4.0): place positions, trimmed and adapted
- [Perpetuity](https://github.com/wShimp/Perpetuity) (MIT): gang hideouts
- PengVIn (GPL-3.0): `pengvin_mod.h`, the mod interface
- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT): the script engine this mod runs on

Vibe-coded with Claude, tested in the game by hand.

## Licence

[GPL-3.0-or-later](LICENSE). Third-party notices are in [`licenses`](licenses).

This is an unofficial fan project, not affiliated with Rockstar Games or Take-Two Interactive. It contains no game files.
