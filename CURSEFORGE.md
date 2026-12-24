# Waystride

A leveling route planner for WoW Forever. No prebuilt routes: every time something changes, Waystride rebuilds the route from what your character has actually done, plus their level, race, class, faction and position.

Built for WoW Forever client 1.60.1. Version numbers follow the client: 1.60.1-1 is the first release for 1.60.1.

## Required

- [Questie](https://www.curseforge.com/wow/addons/questie): Waystride reads quest, NPC and object data from QuestieDB, which comes with Questie.

## Recommended

- [Shortest Path Forever](https://www.curseforge.com/wow/addons/shortest-path-forever): terrain-aware navigation along the route.
- [Legacy Forever](https://www.curseforge.com/wow/addons/legacy-forever): Legacy challenge objectives on the map, and exploration detours in your route.

## Optional

- [TomTom](https://www.curseforge.com/wow/addons/tomtom): the arrow when Shortest Path Forever is not installed.
- [Waypoint UI](https://www.curseforge.com/wow/addons/waypointui): the game's waypoint as a 3D navigator.

Without any arrow addon, Waystride uses its own built-in arrow. In game, `/ws addons` lists all of these with their status and links.

## What it does

- Plans the next quests, objectives and turn-ins in the fastest order from where you stand, across zones, with flights, boats and your hearthstone.
- Shows the current step in a card, with the next ones below, and points an arrow at it (Shortest Path Forever, TomTom, Waypoint UI or a built-in arrow).
- Normal and hardcore modes. Hardcore keeps quests below your level, rates danger, stays close to home and grinds rather than making long trips at low level. Dangerous quests can be deferred to a higher level with one click.
- Follows prerequisite chains, class quest chains (totems, forms) and timed quests, and picks up items for other quests on the way.
- Auto flight, auto accept and turn-in, training, vendor shopping and repairs along the route.
- Hunter pet catch-up: grind spots where you and your pet both gain XP.
- Kills to level panel for you and your pet, with XP per hour and time to level.
- Focus on a zone or a quest for a change of pace, clean up every quest left in a zone, or explore a zone for Legacy completions.
- Holiday event quests (opt-in).
- Settings are per character, with shareable profiles.

## Getting started

Type `/ws` for the step card and `/ws help` for every command. `/ws config` opens the settings. If something looks wrong, `/ws report` puts what Waystride sees in a window you can copy.

## Source and bug reports

The code, the data-building scripts and the tests are on GitHub: https://github.com/ajones1342/Waystride. Bug reports are welcome there as issues; paste the output of `/ws report`.

## License

GPL-3.0-or-later. Exploration data comes from Legacy Forever, holiday quest lists from Questie and travel data from Leveling Advisor, all GPL; see NOTICE.md.
