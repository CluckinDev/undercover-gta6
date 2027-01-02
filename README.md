# Undercover

**Take the clothes off a body and pass for one of them.**

A single-player mod for GTA VI on PC.

[![Watch the video: WAiNK IT 2.0, Undercover and Lost Weapons together](https://i.ytimg.com/vi/P6q8t5e-0Uw/hqdefault.jpg)](https://youtu.be/P6q8t5e-0Uw)

*Watch the video: WAiNK IT 2.0, Undercover and Lost Weapons together.*

Inspired by the disguises of the **Hitman** games.

![Take the clothes](media/1-take-clothes.gif)

![Walk in](media/2-walk-in.gif)

> **Work in progress.** It is playable, but some things are not solved yet. See [Still to fix](#still-to-fix).

Knock someone out, or worse, and use the **TAKE CLOTHES** prompt. Their colleagues take you for one of their own, and their places open up to you. As long as you do not get too close.

## Features

- Works with police, six gangs, security, medics, firefighters, builders, the military and shop staff.
- You can also take the clothes of most other people, though not all of them. Those are just for the look: they do not disguise you as anyone.
- They know each other: stay too close for too long and suspicion rises, on the game's own detection gauge. Leaders notice sooner and from farther away.
- Running, crouching or drawing a weapon makes it worse. Walking and staying behind them helps.
- **Restricted areas are the game's own.** In the right outfit you can walk in without trespassing. Blow your cover and it counts again.
- Someone is looking? With [Animations](https://github.com/CluckinDev/animations-gta6), use **Nearby spot** to lean, wait or look busy like everyone else.
- If your cover is blown, that outfit is burned. The police put a star on you. Your own clothes stay where you left them.
- You can also change back at the open trunk of the last car you drove.
- No text on screen, and nothing happens during missions.
- The prompts follow the game's language: English, German, French, Italian, Spanish, Portuguese, Polish, Russian, Korean, Japanese and Chinese. Native speakers have not checked them: to fix one, edit `undercover/scripts/lib/infiltration_langue.luau`.

## Works with

Optional: each mod also runs on its own.

- [Animations](https://github.com/CluckinDev/animations-gta6): use **Nearby spot** while disguised to blend in.
- With [WAiNK IT 2.0](https://github.com/CluckinDev/waink-it-2.0-gta6): when you cut the power at night, colleagues recognize you much more slowly.
- [Lost Weapons](https://github.com/CluckinDev/lost-weapons-gta6): walk into the police station in uniform and get your weapons back.
- [Loose Ends](https://github.com/CluckinDev/loose-ends-gta6): taking someone's clothes leaves your prints.

## New in 0.8.3

- **Gang disguises are back**, for six gangs. Each outfit only opens that gang's own places.
- **Hold** the button to take clothes, and to take yours back from the bag.
- Clothes you take are added to your wardrobe.
- An arrow above people's heads shows who is getting suspicious, next to the arc of the game's gauge.
- Harder: colleagues notice you sooner. They turn to you, then question you, then see through you.
- In uniform, the police forget the description they had of you.
- **BLEND IN is gone.** Use **Nearby spot** from Animations instead: it does the same thing, better.
- Loading another save no longer puts the last uniform back on.

## Thanks to Solilord

- **The Windows port** of the native part: restricted areas and the detection gauge. See [Windows](#windows).
- **The translations** of the prompts.
- **Changing back at the trunk of your car.** I rewrote it, and have not played this version yet.

I play on Linux and have not tested the Windows plugin myself.

## Requirements

- GTA VI **1.0.2.1**. Other versions are not supported.
- [VISE](https://github.com/letilav0/VISE) **0.9.5 or newer**. Developed with a lightly modified 0.9.5. Everything the mod asks of VISE also exists in 1.3.0, the latest version, but it has not been tested with it in the game.
- Linux with **PengVIn**, or Windows with a runner that loads VISE plugins: read [Windows](#windows) first.

## Install

### Linux (PengVIn)

1. Download `undercover-0.8.3-pengvin.zip` from the **Releases** page.
2. Extract the `undercover` folder into PengVIn's `mods` folder, usually `~/.local/share/PengVIn/mods`.
3. Turn on VISE and Undercover in PengVIn, then restart the game.

### Windows

**New.** Solilord played it with Suspect Classic and the 0.5.18 scripts; since then, only offline tests have run. LARP-based runners are not tested yet. Undercover also needs its native part on Windows: `undercover.asi`, a VISE plugin that does what the Linux module does (restricted areas and the detection gauge). It runs inside VISE, so it is meant for every runner that can load VISE plugins, such as Suspect Classic and the LARP-based ones. VISE needs to support game hooks (plugin ABI 1.6 or newer; checked with 0.9.10).

1. Build `undercover.asi`: run `windows\build.cmd test` with Visual Studio 2022 (C++ tools) installed.
2. Copy `windows\build\undercover.asi` into VISE's `plugins` folder.
3. Copy the contents of `undercover\scripts` into VISE's `scripts` folder next to it, and let the folders merge.
4. Restart the game. `vise.log` then says `[Undercover] restricted areas: ready, gauge: ready`.

**Not on Windows yet:** the arrows above people's heads, new in 0.8.3. The gauge shows people who are off screen; someone suspicious in front of you turns to you, but gets no arrow.

Without `undercover.asi` the scripts still run, but the game counts you as trespassing in any outfit and the gauge does not show.

## Settings

Settings are at the top of the scripts. The names and comments in the code are in French.

- `undercover/scripts/infiltration.luau`: Distances, how fast suspicion rises and falls, and what makes it worse.

## Still to fix

- On Windows, the arrows above people's heads are missing, and only Suspect Classic has been tried so far: see [Windows](#windows).
- The game's wardrobe wheel still shows your usual outfit as the current one while you are disguised.
- A bag taken with the clothes cannot always be removed.
- Hats and glasses are not taken, and yours stay on.

If you solve one of these, a pull request is very welcome.

## Known limits

- Only clothes from someone of the same sex as your character.

## Build from source

`./build.sh` compiles the small native module with any C compiler and puts the archives in `dist/`. For Windows, `windows\build.cmd` compiles the VISE plugin.

## Make it yours

Fork it, take it apart, fix what bothers you, or use it as the starting point for your own mod. You do not need to ask. The licence only asks that you keep the credits and share your version's source under the same terms.

## Credits

- [GTA VI Landmarks Data](https://gtadb.org) by gtadb.org and contributors (CC BY 4.0): place positions, trimmed and adapted
- PengVIn (GPL-3.0): `pengvin_mod.h`, the mod interface
- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT): the script engine this mod runs on, and `windows/sdk/vise.h`, its plugin interface

Vibe-coded with Claude, tested in the game by hand.

## Licence

[GPL-3.0-or-later](LICENSE).

This is an unofficial fan project, not affiliated with Rockstar Games or Take-Two Interactive. It contains no game files.
