# Undercover

**Take the clothes off a body and pass for one of them.**

A single-player mod for GTA VI on PC.

Inspired by the disguises of the **Hitman** games.

![Take the clothes](media/1-take-clothes.gif)

![Walk in](media/2-walk-in.gif)

> **Work in progress.** It is playable, but some things are not solved yet. See [Still to fix](#still-to-fix).

Knock someone out, or worse, and use the **TAKE CLOTHES** prompt. Their colleagues take you for one of their own, and their places open up to you. As long as you do not get too close.

## Features

- Works with police, security, medics, firefighters, builders, the military and shop staff.
- You can also take the clothes of most other people, though not all of them. Those are just for the look: they do not disguise you as anyone.
- They know each other: stay too close for too long and suspicion rises, on the game's own detection gauge. Leaders notice sooner and from farther away.
- Running, crouching or drawing a weapon makes it worse. Walking and staying behind them helps.
- **Restricted areas are the game's own.** In the right outfit you can walk in without trespassing. Blow your cover and it counts again.
- Someone is looking? **BLEND IN** appears near a spot where your character can lean, wait or look busy like everyone else.
- If your cover is blown, that outfit is burned. The police put a star on you. Your own clothes stay where you left them.
- You can also change back at the open trunk of the last car you drove, or of one of your own cars.
- No text on screen, and nothing happens during missions.
- The prompts follow the game's language: English, German, French, Italian, Spanish, Portuguese, Polish, Russian, Korean, Japanese and Chinese. The texts are in `undercover/scripts/lib/infiltration_langue.luau`.

## New in 0.5.18

- Rebuilt around the game's own restricted areas and detection gauge.
- BLEND IN uses real spots of the scenery.
- The change of clothes is hidden by the game's rise to the sky.
- Gang disguises and gang hideouts are gone: their clothes are now only clothes.

## Requirements

- GTA VI **1.0.2.1**. Other versions are not supported.
- [VISE](https://github.com/letilav0/VISE). Developed with a lightly modified 0.9.5, and not tested yet with the standard version.
- Linux with **PengVIn** for the full mod. There is a reduced Windows version: read [Windows](#windows) first.

## Install

### Linux (PengVIn)

1. Download `undercover-0.5.18-pengvin.zip` from the **Releases** page.
2. Extract the `undercover` folder into PengVIn's `mods` folder, usually `~/.local/share/PengVIn/mods`.
3. Turn on VISE and Undercover in PengVIn, then restart the game.

### Windows

**Experimental, reduced, and not tested yet.** The disguises should work, but the heart of the mod is missing. Part of Undercover is a native Linux module, and nobody has made a Windows version of it.

| | Windows |
|---|---|
| Taking clothes, and getting your own back | Should work |
| Colleagues taking you for one of them, getting suspicious, blowing your cover | Should work |
| BLEND IN | Should work |
| **Walking into restricted areas in the right outfit** | **Does not work** |
| **The detection gauge** | **Does not show** |

Why it matters:

- **Restricted areas are the whole point of a disguise.** Without the module, the game still counts you as trespassing, even in the perfect uniform. You can pass for an officer in the street, but not walk into the police station.
- **Without the gauge, you cannot see suspicion rise.** It still does, so your cover can be blown with no warning.

I publish it anyway in case someone wants to take it further on their side. The missing part is in `undercover/src/undercover.c`: it hooks the game's own restricted area checks and its detection gauge, with the addresses for GTA VI 1.0.2.1. It would need to be ported to a Windows plugin. If you do it, please open an issue or a pull request.

1. Download `undercover-0.5.18-vise-scripts.zip` from the **Releases** page.
2. Extract it into the folder that already holds VISE's `scripts` folder, and let the folders merge.

## Settings

Settings are at the top of the scripts. The names and comments in the code are in French.

- `undercover/scripts/lib/undercover_settings.luau`: Turn your own clothes at the open trunk of a car on or off, and choose which cars count.
- `undercover/scripts/infiltration.luau`: Distances, how fast suspicion rises and falls, and what makes it worse.

## Still to fix

- On Windows, restricted areas and the detection gauge: see [Windows](#windows).
- The game's wardrobe wheel still shows your usual outfit as the current one while you are disguised.
- A bag taken with the clothes cannot always be removed.
- The game cannot load an outfit taken from someone else. If you saved in one, you get your own clothes back a few seconds after loading.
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
- PengVIn (GPL-3.0): `pengvin_mod.h`, the mod interface
- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT): the script engine this mod runs on

Vibe-coded with Claude, tested in the game by hand.

## Licence

[GPL-3.0-or-later](LICENSE).

This is an unofficial fan project, not affiliated with Rockstar Games or Take-Two Interactive. It contains no game files.
