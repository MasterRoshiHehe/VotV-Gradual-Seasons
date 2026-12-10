# VotV Gradual Seasons

A UE4SS Lua mod for **Voices of the Void** that makes seasons follow **in-game days** instead of your PC's real date,
with random season lengths and gradual changes between seasons.

Made with AI assistance (Claude). Personal project, works flat and in VR.

## What it does

The game's own **Weekly season** rule picks the season from the real calendar week. With this mod, that rule follows
the days in your save instead:

- **Order:** summer, autumn, winter, spring, then repeat (the game's own weekly order), starting with summer on day 1.
- **Random lengths:** each season lasts a random 10 to 20 in-game days. The calendar is fixed per save (from the
  save's name), so reloading never rerolls it, and different saves get different calendars.
  One in-game day is 75 real minutes on Normal difficulty (game files: day length 4500 s x difficulty factor).
- **Gradual change:** over 2 in-game days around each change, ground snow builds up or melts and the season tint
  slides from one season to the next. Grass, pines, ice and winter sounds switch at the halfway point.
- **Snow before winter:** it snows for 1 in-game day before the ground starts turning white.
  Snowy pines and ground snow come and go everywhere at once.
- **Pines one by one (optional, off by default):** in changes without winter (e.g. summer to autumn), pines switch
  to the new season's pine one at a time, in random order.
- **Everything stays in step:** leaf fall, indoor echo and icy sleds follow the new season right after a change,
  not only after a reload.
- **Loading a save** shows that save's season a few seconds after the world appears.

It only acts on saves with the **Weekly season** rule ON. Saves with a permanent season, weekly off (real month)
or Christmas on are left to the game. Your save's rules are never changed.

## Settings

With the Haunt mod installed: press **F7 > Gradual Seasons**. Without it, edit
`%LOCALAPPDATA%\VotV\gradualseasons_settings.txt` while playing (re-read every second).

| Setting | Default | What it does |
|---|---|---|
| Current season | (read-only) | Season, day, when it ends, and any change in progress |
| Seasons follow in-game weeks | ON | Turns the mod on or off (off = the game's own pick) |
| Shortest season / Longest season | 10 / 20 days | Range for each season's random length |
| Season change fade | 2 days | Length of the gradual change, 0 = instant |
| Snowfall before snow cover | 1 day | How long it snows before the ground turns white |
| Pines change one by one during the fade | off | Tree-by-tree pine changes (non-winter changes only) |
| Pine swaps per tick | 150 | Speed of the tree-by-tree change vs. stutter |
| Change season while playing | ON | Off = the season only changes when you load a save |

## Install

Requires UE4SS (for example through r2modman's Voices of the Void profile).
Download `VotV_GradualSeasons-<version>.zip` from [Releases](https://github.com/MasterRoshiHehe/VotV-Gradual-Seasons/releases)
and put its `GradualSeasons` folder into your UE4SS `Mods` folder (or copy `Scripts` and `enabled.txt` from this repo
into `<UE4SS Mods folder>\GradualSeasons\`).
Log: `[GradualSeasons]` lines in UE4SS.log and `%LOCALAPPDATA%\VotV\gradualseasons.log`.

## How it works

The mod calls the game's own season update (`mainGamemode` "Update Season") with the wanted season, by setting
the permanent-season rule for the length of that one call and putting it back right after. The fades use the
same material parameters the game sets (`snowness`, `season`), the snowfall uses the game's own weather
(snow is its rain with snow turned on), and pines use the game's own pine meshes. No game files are changed or
included.

## Tests

Offline tests with a mocked UE4SS and game (Lua 5.4):

    lua5.4 test/t_gradualseasons.lua Scripts/main.lua
    lua5.4 test/t_migrate.lua Scripts/main.lua

## License

MIT, see LICENSE.
