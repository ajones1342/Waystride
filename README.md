# Waystride

Waystride is a leveling route planner for WoW Forever. It does not ship prebuilt routes. Every time your state changes, it rebuilds a route from what your character has already done, plus their level, race, class, faction and position.

Source, issues and releases: https://github.com/ajones1342/Waystride

## Requirements

- WoW Forever client 1.60.1 (interface 16001)

Required:

- [Questie](https://www.curseforge.com/wow/addons/questie). Waystride reads its quest, NPC and object data from QuestieDB, the quest database that comes with Questie. Without it, `/ws` explains what is missing.

Recommended:

- [Shortest Path Forever](https://www.curseforge.com/wow/addons/shortest-path-forever): Waystride hands it the route for terrain-aware navigation.
- [Legacy Forever](https://www.curseforge.com/wow/addons/legacy-forever): Legacy challenge objectives on the map, and exploration detours in your route.

Optional:

- [TomTom](https://www.curseforge.com/wow/addons/tomtom): the arrow when Shortest Path Forever is not installed.
- [Waypoint UI](https://www.curseforge.com/wow/addons/waypointui): shows the game's waypoint as a 3D navigator.

Without any of the arrow addons, Waystride uses its own built-in arrow.

At login, Waystride says when Shortest Path Forever or Legacy Forever is not installed or is turned off, and what each adds, with its CurseForge link. `/ws addons` opens the links in a window you can copy from, since chat cannot open them. Turn that note off with the "Warn when a recommended addon is missing" setting or `/ws addons warn off`, or leave out one addon with `/ws addons ignore spf` or `/ws addons ignore legacy` (add `off` to bring it back). `/ws addons` shows every addon above, required, recommended and optional, with its status and link, any time.

## Versions

Version numbers follow the client: `1.60.1-1` is the first Waystride release for WoW Forever client 1.60.1, `1.60.1-2` the next, and the number after the dash goes back to 1 when the client updates. Releases before this scheme were numbered 1.0.0 to 1.5.2. CHANGELOG.md lists what changed in each.

## Installing

Copy the `Waystride` folder into `World of Warcraft/_forever_/Interface/AddOns/`, alongside QuestieDB. If the Forever client folder has a different name on your install, use that one. Enable Waystride in the AddOns list.

The first login after installing builds a quest index in the background. The step list shows "Building quest index..." until it finishes, usually within a second or two.

## How it plans

1. It reads every quest from QuestieDB and keeps the ones your character can do now. It checks race and class masks (including the Skyborne bits above 32), faction, level range, prerequisites, exclusive quests, breadcrumbs, reputation and required spells. Holiday quests and profession quests are left out.
2. It applies mode rules (see below).
3. It scores each quest by XP for your level, using Forever's level-difference penalty. Quests that unlock follow-ups get partial credit for the follow-up XP, and class quests get a boost.
4. It estimates time: travel between stops (walking, mounted, or one flight hop between flight masters you know), plus time spent on objectives based on kill counts, drop rates, mob level and your measured pace.
5. It builds the route by cheapest insertion. Quests already in your log go in first. Then it keeps adding whichever quest adds the most XP per extra second, until the planning horizon is full. Each quest's pickup comes before its objectives, and its objectives come before its turn-in. The route never goes over your quest log cap. When a quest goes into the route, any follow-ups it unlocks become eligible and are placed after its turn-in.
6. It tidies the route by moving individual stops to cheaper positions.

The route is stable. As you play, it keeps its order and only adds quests that become available (a chain's next quest, a new level's quests) or drops ones that no longer apply. Accepting a quest the route already planned just moves to the next step. A full rebuild only happens when you change a setting, skip a quest, or press Replan.

## The step list and settings

The top of the step list is a card for the current step: what to do, who gives or takes the quest, how far away it is, and a live objective tracker with progress bars. Before you accept a quest, the tracker shows a preview of its objectives. Under the card are the upcoming steps, each with an icon. The thin bar under the title is your XP for this level, and the blue section ahead of it is the XP the current route will earn. Drag the list anywhere; it remembers where you put it. The minus button collapses the upcoming steps.

Steps name the quest giver and turn-in NPC or object, for example "Accept: Cutting Teeth from Gornek". Quests that start from an item are planned once that item is in your bags, as "Use [item] to accept".

The bar at the top shows the route mode, the route's time, a pause button and a menu button. Click the mode to change it or to base the route on a zone or quest. The menu has replan, turn-in run, gear, info, hiding the upcoming steps, and settings.

Right-click the menu button to open the settings window. You can also open it with `/ws config`, by left-clicking Waystride in the minimap's AddOns menu, or from Options > AddOns. Settings cover mode, arrow, how many upcoming steps to show (0 to 12), planning horizon, the level limits for each mode, elite and dungeon quests, and your starting pace. Shift-click the + and - buttons to change a number in bigger steps.

### Profiles

Settings are per character. Each character has its own profile, named after it ("Raven - Forever"), and changing a setting on one character leaves the others alone. When you first log in on 1.5.0, each character's profile starts as a copy of the settings you had before, so nothing resets.

The Profiles... button at the top of the settings window can switch this character to another profile (characters on the same profile share its settings, handy for a set of hardcore alts), copy another profile's settings into yours, start a new profile from your current settings, reset yours to defaults, or delete one. A profile another character is still on can't be deleted. The same from chat: `/ws profile list`, `/ws profile use <name>`, `/ws profile copy <name>`, `/ws profile new <name>`, `/ws profile reset` and `/ws profile delete <name>`. Names can be shortened, so `/ws profile copy nibb` works.

Mode (normal or hardcore), skipped quests, the focus, cleanup and exploration were already per character and stay that way. What Waystride learns about quests (the harvester) stays account-wide.

## Normal and hardcore modes

Each character has its own mode, so hardcore and normal characters can share one install. Forever's Hardcore ruleset arrives after launch with permanent death; hardcore mode is built for it and works on any ruleset in the meantime.

Normal mode allows quests up to 2 levels above you (`/ws above <n>`). It includes elite quests and excludes dungeon quests by default. In a group of three or more, elite quests join the route.

Hardcore mode only allows quests at least 2 levels below you (`/ws lead <n>`). It excludes elite and dungeon quests, objective mobs must be at least one level below you, and it refuses any quest whose danger is at or above the ceiling (70 by default). If a quest already in your log becomes unsafe, it drops out of the route. Through level 6 the level lead is skipped, since starting zones have nothing below you to do (`/ws hcfree <n>`; 0 turns it off). When nothing safe is left, the route sends you to the best nearby grind spot until the level where quests open up again. Two exceptions: a quest in your log that is already finished always gets its turn-in, since the risky part is behind you, and in your race's own starting zone the cap is your level instead of the lead. That matters for Skyborne, whose starting zone, Zephras Isle, runs up to level 13; without it a level 8 hardcore Skyborne would be sent off the island for level 5 quests elsewhere. The danger ceiling, elite and dungeon rules still apply there.

Hardcore also stays close to home. A quest more than 2 zones away gives way to grinding near you, because a long trip at low level is the riskier choice: the card says "Grind to level N" and why. Walking across a zone border or taking a boat or zeppelin enters a zone; a flight only counts where it lands; a place with no known way there at all (Zephras Isle's airship is not in the travel data yet) counts as too far. Quests in your log, class chain quests and a focus you chose are never left out for distance. Change the limit with the "Hardcore: farthest quest, in zones" setting or `/ws hczones <n>`; 0 turns it off.

## Danger

Every quest gets a danger score from 0 to 100, shown on the current step ("Danger: Low", "Moderate", "High" or "Deadly") with the mob levels. The score adds up:

- Quest and mob levels above yours
- Elite objectives, and elites standing near the objective
- How tightly the objective mobs are packed
- Quest types that kill careful players: escorts, ambushes, waves, timed defenses
- What your account has lived through: near-deaths (below 30% health) and deaths on that quest or nearby

The planner trades XP per minute against danger with a setting per mode: "Danger cost" is 20% in normal mode and 70% in hardcore by default. Walking through zones well above your level costs extra time in the travel graph (four times as much in hardcore), so routes go around or fly over them. The info window (`/ws info`) opens the Why tab with every reason behind the current step's score, and `/ws danger <questId>` prints any quest's score.

When health or mana is low before a fight, the step card says "Rest first". In hardcore it also shows whether your Hearthstone is ready.

Near-deaths and deaths are kept in the Log tab and shared with every character on your account through the danger score. Export your data to share them with friends.

### Danger on the way

The walk between two stops counts too. Waystride knows where mobs spawn, so it marks the places near mobs three or more levels above you, elites, the other side's guards, and spots where a character on this account died or had a close call. Walking through them costs extra when the route is put together: stops are ordered to avoid them, and quests behind them have to be worth it. The times you see leave that extra out.

The step card says "On the way: ..." with the worst thing on the straight line to your step. When you use the game's waypoint, TomTom or Waystride's own arrow, it first points to a spot beside the camp when that avoids most of the danger. Shortest Path Forever finds its own way, so with it you get the safer order and the warning only.

This uses spawn points. Patrols, walls and hills are not known, so it lowers the risk and does not remove it. "Avoid danger on the way" in settings is on in hardcore by default, and can be always on or off. A safer route can hold a little less XP.

## Dungeons

The Dungeons tab ranks the dungeons for your level by the XP of the quests you can do now plus the run's kill XP, and lists what to pick up before you go. "Prepare" adds those pickups to the route, ending at the entrance. Lockouts are tracked from the time you enter; Classic Hardcore locks each dungeon for 24 hours below level 60, and the lockout hours are a setting in case Forever differs. Dungeon quests in your log are handed in once complete.

## Legacy

The Legacy tab (`/ws legacy`) has two parts.

Recommended perks: the best way to spend this character's points (16 per character at launch, or fewer if your account has earned fewer). The build depends on the character: leveling builds favor Well Rested and Thrill of Adventure, a fresh alt below level 10 takes Talented, hardcore favors Thrill of Adventure, Field Medicine and High Alert and skips the death perks (Reinforce, The Quick and the Dead), and level 60 builds lean toward Frequent Flier, food buffs and reputation. Classes that use vendor reagents value Reagent Economy, and gatherers value Bountiful Harvest. Waystride checks every combination of ranks against each perk's prerequisite and tree point gate, so the build is always one you can actually buy. Perk data comes from the published Forever guides; each tree's tier 4 capstone is not confirmed yet, so it is left out.

Unlock guide: the Legacy challenges you can finish next, read live from the game, best first. Your own class's next level milestone comes first, then the dungeon final bosses still missing for the Spelunker challenges (those dungeons are marked "Legacy" in the Dungeons tab and ranked higher), Explore Azeroth, professions, raids at 60, and other classes' milestones.

With Legacy Forever installed, Waystride also adds nearby undiscovered areas that count toward Explore Azeroth to your route, when they add 90 seconds or less (a setting).

## PvP

Waystride avoids PvP unless you turn on "Include PvP" in settings (or `/ws pvp on`). While it is off, battleground quests stay out of the route, and PvP Legacy challenges and perks (such as For Great Honor) stay out of the guide and the recommended build.

## Navigation

With Shortest Path Forever installed, `/ws arrow auto` (the default) hands it the next few steps of the route through its public API. Shortest Path then plans the actual journey: walking paths over the real terrain, flights, boats, zeppelins, the tram, portals and your Hearthstone, with directions in the objective tracker and the route drawn on the world map and minimap. Its travel time to the current step shows on the step card. Stops are held, so Shortest Path waits at each stop until Waystride sees the step done. Settings let you choose how many steps it draws the route through (default 3).

Without Shortest Path Forever, auto uses Blizzard's user waypoint when Waypoint UI is installed (Waypoint UI draws that waypoint as its 3D navigator), otherwise TomTom's Crazy Arrow, then Blizzard's waypoint. With both Shortest Path Forever and Waypoint UI, Shortest Path's arrow stays on by default. "Let Waypoint UI show the way" in settings hides it, so that Waypoint UI's marker, which Shortest Path keeps moving along each bend of its route, is the only guide. That pairing has not worked reliably on Forever yet. `spf`, `tomtom`, `blizzard`, `own` and `off` force one choice. `own` is a small built-in arrow you can drag anywhere on screen.

Left-click the current step or any upcoming step to point navigation at it. Right-click to skip that quest.

## Other zones, travel and flight paths

Quests are not limited to your current zone. Every quest your character can do is considered, wherever it is, including follow-ups in a chain that continue somewhere else and quests already in your log. For each zone, Waystride also weighs the best few quests there without travel. When a zone you have not visited yet has several good quests, the first one is credited with part of their value, so the planner can decide a trip is worth it.

Travel time comes from a travel graph. Walking from one zone to the next goes through the zone border crossings found in the game's terrain, so mountain walls count. The graph also has the boats, zeppelins, the Deeprun Tram and portals your faction can use, the flight masters this character knows, and your Hearthstone when it is off cooldown. The step card names the way, for example "Zeppelin to Tirisfal Glades" or "Hearthstone to Razor Hill, then fly to Crossroads", and the arrow points at the next place on the way: a pass out of the zone, a dock or a flight master. Waystride learns your Hearthstone location when you bind it, or the first time you use it.

With "Auto-select flight paths" on (the default), opening a flight map takes the flight on the planned way. When Shortest Path Forever is guiding, Waystride takes the same flight it planned. Hold Shift while talking to the flight master to choose yourself, or turn it off with `/ws autoflight off`.

## When a quest giver has nothing for you

The quest data is sometimes wrong about who gives a quest, or misses a requirement. When you talk to an NPC the route sent you to and the quest is not on offer, Waystride sets that quest aside for this character, says so in chat, and replans. It tries the quest again at your next level or once you have finished another quest. A pickup that is waiting on a turn-in you have not made yet is never set aside. If the NPC has no gossip or quest window at all, Waystride cannot tell; right-click the quest in the Up Next list to skip it, or use `/ws skip`.

## Class quest chains

Class quest chains (Shaman totems, Druid forms, Warlock pets, Warrior stances and the like; a class quest is one open to a single class) go to the front of the route as soon as they open, travel and all, with each follow-up joining once the quest before it is in the route. Their time does not count against the route's time limit, so the usual leveling quests still fill in behind them. Only one of a set of alternative quests (the same breadcrumb from several givers) is ever routed. Turn this off with "Focus class quest chains" in settings.

## Dangerous quests: now or later

The step card shows each quest's danger. For High or Deadly quests it also has a "Wait until 34" button in its bottom corner: 34 is the lowest level up to six above yours where the danger drops below High. Click it to put the quest off until then, shift-click to wait two levels longer, or right-click to keep the quest and stop showing the button for it. Hovering the button shows why the quest rates as dangerous. When a dangerous class quest is coming up in the next few steps, Waystride asks once: "Do it now" or "Wait until 34". "Ask about dangerous quests" in settings can ask about every quest instead, or never.

Any quest can be deferred with `/ws defer` while it is the current step, or `/ws defer 36` for a level of your choosing. Deferred quests are looked at again at every level-up and come back into the route as soon as their danger drops below High, or when the chosen level arrives. The Why tab lists them, `/ws undefer <id>` brings one back early and `/ws undefer all` brings them all back.

Friendly NPCs you only talk to no longer count as dangerous mobs: the level 60 Great Bear Spirit in the Druid bear form chain used to rate as Deadly.

## Focus: a change of pace

Sometimes you want to go somewhere new for a while. Clicking the mode at the top of the step list opens a menu: the zones with quests for you right now, best first, each with how many quests and roughly how much XP, and under each zone its quests. Pick a zone to base the route on it, or pick a quest to do it first and build the rest of the route around its zone. "This zone" focuses where you stand, and "Clear focus" goes back to normal planning. Each zone also has "Clean up <zone>", and below the zone list are "Clean up a zone" (every zone, grey ones like Elwynn Forest included, with checkboxes for elite and for dungeon/raid quests) and "Explore a zone". Focus, cleanup and exploration replace each other; only one is on at a time. The header shows "Focus: Hillsbrad Foothills" while it is on.

While a focus is on, quests elsewhere wait, even ones in your log. Training and vendor stops still come along. When the zone has nothing left for you at your level, the focus clears itself and says so. The Focus tab in the info window lists the zones too, and `/ws focus hillsbrad`, `/ws focus here`, `/ws focus <quest name or ID>` and `/ws focus off` do the same from chat. A focus lasts across sessions until you clear it.

## Zone cleanup

For completionists. Zone cleanup routes every quest left in one zone that this character can do, grey ones included, with no time limit and no XP ranking, until the zone is finished. Start it in the zone you are in with `/ws cleanup here` or the Clean up this zone button on the Cleanup tab of the info window, or name a zone with `/ws cleanup westfall`. `/ws cleanup off` goes back to leveling, and the cleanup ends on its own once every quest in the zone is done.

A quest belongs to a zone when the quest data files it there or its quest giver stands there. Quests for another race, class or faction, repeatable quests, holiday quests and profession quests are left out of the zone's total. Chains are done in order, including earlier quests from other zones that a zone quest needs. The route keeps its order as it updates, the 40-quest log limit still applies, and quests that do not fit join once you have handed some in.

Elite quests and dungeon/raid quests are left out unless you add them. The two are separate choices: the "Zone cleanup: include elite quests" and "Zone cleanup: include dungeon and raid quests" settings, the matching checkboxes in the focus menu's "Clean up a zone", the Extras button on the Cleanup tab (it steps through none, elite, dungeon/raid, both), or `/ws cleanup elite on` and `/ws cleanup dungeon on` (`/ws cleanup group on` sets both). Dungeon and raid quests are picked up with the rest; their turn-ins join the route once the dungeon is done, and anything that follows them in a chain waits until then.

The Cleanup tab shows the zone's progress (for example "Westfall: 12 of 55 quests done"), quests unlocked by earlier ones, quests that open at a higher level with the level they open at, elite and dungeon/raid quests, and anything that cannot be done right now with the reason, such as a starting item you do not have or an earlier quest that is out of reach.

## Main quests mode

The route has three modes, set per character: Leveling (the default, fastest XP), Main quests and Completionist. Click the mode at the top of the step list to pick one, or with "Route mode" in settings. Hardcore is a separate switch and works with all three.

In Main quests mode the main quests set the route and side quests fill the gaps. The game's quest data does not mark main quests, so Waystride counts a quest as main when it:

- sends you out of its zone into a higher level zone,
- is one of the highest XP quests of its zone (up to five), or
- has to be done to unlock one of those.

**Staying in your level range.** A main quest waits until you are high enough for it, and a quest that leads to a new zone also waits until you are high enough for that zone. Until then, side quests fill in: first the ones that cost little extra travel (3 minutes; the "Main quests: side quest detour" setting), then others at your level. When those are too far away to be worth it, the route ends with a grind spot until your next level.

**Your own route.** The route is planned from where you stand. If you go somewhere else, it is planned again from there. Each character also leans a little towards different zones and side quests, so characters in the same place do not all get the same route. Where you stand makes the biggest difference; from the same spot, most main quests are shared and the rest varies.

The step card says "Main quest" and why, or "Side quest". `/ws main` lists the main quests of the zone you are in.

Elite and dungeon quests follow their own settings, and a zone's biggest quests are picked from the ones those settings allow. Class quests keep their own priority. Repeatable quests and job board "Missions" never count as main.

## Completionist mode

Off by default, per character. Turn it on with "Route mode" in settings, by clicking the mode on the step list, or with `/ws completionist on`. Waystride then finishes one zone at a time: every quest there this character can do, grey ones included, and every area of its map, in one route. When nothing is left there for now it picks the next zone by itself. It is slower than normal leveling, and leaves nothing behind. It starts in the zone you are standing in, unless there are older zones to catch up on.

**Zone order.** Pick it with "Completionist: zone order" in settings, in the focus menu while the mode is on, or with `/ws completionist history`, `level` or `near` (these also turn the mode on).

- **My old zones first** (default): the zones you have already quested in, lowest level first, then new ones.
- **All, lowest level first**: every zone under your level that has quests your race and class can do, or map areas you have not uncovered (for the Legacy exploration completions), whether you have been there or not. Cities count by the level of their quests. A zone you finished comes up again once going back is worth the trip.
- **Best nearby**: the zone you stand in, then whichever has the most to do for the trip.

**How it knows your old zones.** The game knows every quest you have completed, so Waystride can tell where you have quested: any zone where you finished three or more quests that start there. When the mode starts, those zones come first, from the lowest level to the highest, together with the zone you are standing in. Zones with nothing left are passed over. After that it goes on to new zones. Zones your character cannot quest in are left out: the other faction's home zones, and Zephras Isle unless you are Skyborne. Turning the mode off and on again rebuilds the list. In hardcore, zones past the zone limit come after the nearer ones, in every order.

**Dangerous quests wait.** A quest whose danger is High or worse at your level (45 or more; the "Completionist: come back at danger" setting) is left for later, even one already in your log, and the route comes back for it once its danger drops, once you out-level it, or at the level cap. Quests above your level wait the same way. A finished quest is always handed in, and "Do it now" on the danger prompt overrides the wait.

**When it goes back.** It finishes the zone it is in first. A zone you left something in then comes first once five or more quests are ready there, or when nothing else opens there in the next three levels. Smaller returns compete with new zones on travel time, so you are not sent across the world for one quest every level. When everything safe is done everywhere, it grinds to the level where something opens.

Elite quests, dungeon and raid quests, and holiday quests stay out until you turn on their settings; the first two are shared with zone cleanup. Exploring a zone waits while the zone is above your level, and "Completionist: explore each zone" turns it off. Right-click a map area you cannot reach to leave it out (`/ws unskip all` brings it back). In hardcore, zones farther than the zone limit go last. The other faction's home zones and cities are never explored, and the few quests you can do there wait until the level cap.

Training, vendor and pet stops still come along, including Class training first. The session length does not shorten a completionist route. A focus, a one-off cleanup or an exploration takes over while it is on, and the mode picks up again after. The Cleanup tab shows the current zone's progress, what waits and until which level, and the zones to come back to; `/ws completionist` prints a summary.

## Zone exploration

For Legacy completions. Exploration routes every area of one zone that you have not uncovered on the map yet, in the shortest walk from where you stand, and ends on its own once the zone is fully explored. Each step points at a spot inside the area ("Discover Crystal Lake") and drops off as soon as the game uncovers it on your map, so you do not have to reach the exact spot. The card shows how many areas are left, and the header shows "Exploring 4/12".

Start it from the focus menu ("Explore a zone" lists every zone with areas left, with its level range), the Explore this zone button on the Legacy tab, `/ws explore here`, or `/ws explore westfall`. `/ws explore list` prints every zone with areas left, and `/ws explore off` goes back to leveling. When the zone is above your level, starting it says so and the card keeps the warning in view; in hardcore, take that seriously.

Which areas a zone has comes from Legacy Forever's data, bundled in `Data/Explore.lua`, so Legacy Forever does not need to be installed. Whether you have uncovered an area is read from the game, every second while an area is your current step.

If you stand at the arrow and nothing is uncovered, the arrow moves to another spot in the same area, up to three times. After that the area is left out until you reload. Right-click an area's step to leave it out yourself; `/ws unskip all` brings them all back. Detours for Legacy Forever work the same way.

## Holiday events (opt-in)

Off by default; turn on "Holiday event quests" in settings or `/ws holidays on`. While Winter Veil, Hallow's End, the Darkmoon Faire, the Lunar Festival, Midsummer, Brewfest or another event is on, its quests join the route and go to the front, travel and all, like class chains. Quests that open on set days within an event (Winter Veil presents from the 25th) wait for them. Holiday quests are listed at level 60 in the quest data, but they scale to whoever takes them: Waystride treats them as your level for XP and danger, and opens them at their required level.

Which quests belong to which event comes from Questie's holiday lists. Whether an event is on comes from the game calendar, and from the usual dates when the calendar cannot be read; the Darkmoon Faire moves every month, so it needs the calendar. `/ws holidays` shows which events are on and how many quests they have, and `/ws diag` has a line for it. With the setting off, holiday quests stay out of the route as before, but one you pick up yourself is followed like any quest in your log. Some holiday quests are listed twice in the quest data under one name (Stolen Winter Veil Treats has a Classic and a later version); WoW Forever uses the original Classic version (Stolen Winter Veil Treats is 7042 from level 30, Metzen the Reindeer is 8762 from level 40), so Waystride plans the lowest ID of such a pair and only falls back to the other when the quest giver does not offer it. Once you have either in your log the other is no longer offered. `/ws holidays` also lists what is not open yet and why, such as presents opening on Dec 25 or Metzen the Reindeer opening at level 40.

## Secondary profession rank-ups (opt-in)

Off by default; turn on "Secondary profession rank-ups" in settings. Waystride does not level professions for you. It only sends you where First Aid, Cooking and Fishing open their next rank:

- Expert (cap 150 to 225): at skill 125 and level 20, a stop to buy the Expert book from its vendor and read it. The vendors come from the quest data: Expert First Aid - Under Wraps from Deneb Walker (Alliance, Arathi Highlands) or Balai Lok'Wein (Horde, Dustwallow Marsh), the Expert Cookbook from Shandrina (Alliance, Ashenvale) or Wulan (Horde, Desolace), and Expert Fishing - The Bass and You from Old Man Heming in Booty Bay. These stops are not held back by the detour limit, since the vendors are far apart.
- Artisan (cap 225 to 300): at skill 225 and level 35, the Artisan quests (Triage, Clamlette Surprise, Nat Pagle, Angler Extreme, and the quests that send you to them) are ranked well above their XP so they make the route.

Journeyman stays with the trainers, as before.

## Kills to level panel

A separate panel you can drag anywhere shows your pace and how many kills you have left. The top line has the time to your next level at the route's rate and the route's XP per hour, with the route's own time and XP under it (and the pet grind's time when there is one). With the panel on, these move off the main window's header.

Below that is a row for you and, on a hunter, a row for your pet, each with a progress bar. The kill count is how many kills like your last one it takes to level. Your bar shows rested XP as a lighter stretch past your XP, and the count spends your rested pool on the kills ahead. Quest turn-ins and XP outside combat (exploration) are not counted as kills. When the pet is at your level it cannot level up until you do, and its row says "waits for you". If its bar keeps filling after a kill at your level, the row counts the kills to fill it instead. Notes wrap and the panel grows to fit them.

Turn it on or off under Kills to level panel in settings or with `/ws kills`. `/ws kills lock` stops it from moving and `/ws kills reset` puts it back in its default place.

## Timed quests

When a quest in your log has a timer, its remaining steps move to the front of the route, the one with the least time left first, ahead of everything else including a pet catch-up grind. The step card shows the clock next to the step type, counting down, in gold while the steps left look doable in time and in red when they look longer than the time left. Timed quests further down the list show their clock in brackets.

Waystride remembers which quests turned out to be timed, account-wide. The next time one of them is in a route, its pickup comes right before the rest of its steps, so the clock starts only when you are ready to finish it. The quest data has no timer information of its own, so a timed quest is treated like any other until one of your characters has accepted it once.

## Hunter pets

Waystride checks your pet's level against yours. When the pet falls 3 or more levels behind, the route starts with a grind step at the best nearby spot where the mobs are green to yellow for the pet (above the pet's grey level and at most two levels over it) and never grey to you, so every kill gives you XP as well. A level 33 hunter with a level 24 pet, for example, gets mobs of level 26 and up. When the pet is so far behind that no mob is both, the grind uses the lowest levels that still give you XP and the card says they run above the pet's level. The mobs are always below your own level, and in hardcore they stay below you by your safety lead.

If a quest in your route has you kill mobs within 2 levels of that range, the grind uses them first, wherever they are in the route, since you go there for the quest anyway. The step names the quest ("Kill Nightbane Shadow Weaver (level 27-28) for Worgen in the Woods with Nibbles"), so the kills count twice. Those mobs still have to give you XP and stay below your level, and elites are never used. Mobs that drop a quest item count too. The closest match in level wins, then the nearest. The "Pet grind quest mobs within" setting changes the 2 levels; -1 turns it off.

The step card shows the pet's level against the target and its XP, with an estimate of the kills to its next level, the time the whole catch-up should take and the XP you earn from the same kills. The time and XP/hour at the top of the list are for your quest route only, so the grind does not hide them; hover the XP bar to see both. The step stays first until the pet is within 1 level of you, and the spot is picked again each time the pet levels. Your quest route follows after it. Both numbers can be changed under Hunter pet catch-up in the settings, and Just tell me shows a note on the step card instead of adding the step. `/ws pet` shows the pet's level, how far behind it is and the best spot for it, even before catch-up starts.

## On the way pickups

When something you need to pick up off the ground for another quest in your log, like Fungal Spores or a crate, lies within 60 yards of the straight line from you to the current step, the step card lists it under the step's objectives ("On the way: Fungal Spores for Fungal Spores 0/4"), with its progress bar. Up to two show at a time, nearest first, and the list follows you as you walk. Objects you use rather than loot count too. Quests later in the route that you have not accepted yet are included, counted by what is in your bags and marked "(later)", so you can grab their items while passing. Herbs and ore count when you have the Herbalism or Mining skill for them. Quests that ask for bars (Copper Bar, Bronze Bar and so on) point you at the ore they are smelted from. Secondary crafts (Cooking, First Aid, Fishing) are assumed to be picked up by everyone: their quests are planned like any other once your skill allows, and mob drops they need are listed too ("On the way: Tusk from Bristleback for Tusks (later)"). Change the distance with "On the way pickups within" in settings; 0 turns it off.

## Quest items with no drop source

Some quest items are not looted directly but put together from parts, like the Samophlange Manual from its pages and cover. When the quest data has no source for an item, Waystride sends you to where its parts drop and says so ("Samophlange Manual (made from Samophlange Manual Page) from Venture Co. Enforcer"). An objective in your log with no known place at all gets its own step marked "no known location" before the turn-in, so the route never tells you to hand in a quest that is not done.

## Quests above your level in your log

In normal mode, a quest you already accepted but have not finished waits while it is above your level window (more than the "Quests up to levels above you" setting over your level, 2 by default). It joins the route again once you reach that window. A finished one can still be handed in whatever its level. The Why tab lists the quests waiting in your log with the level each opens at, and `/ws diag` counts them. Hardcore already held these back by its own safety rules.

## Out-levelled prerequisites

Some quests at your level need earlier quests you skipped and have since out-levelled. Waystride looks for these chains, up to three prerequisites deep by default, and offers each one as a unit: the prerequisites in order, then the quest they unlock. A prerequisite's pickup step shows where it leads, for example "Accept: The Lost Tools from Foreman Oslow (1 of 2, unlocks The Everstill Bridge)". A chain is only offered when every quest in it is one your character can take (race, class, faction, not item-started, not PvP unless allowed), and quests already in your log are left to the normal route.

A chain is ranked on the XP of every quest in it against the time all of them take, including travel. Grey prerequisites give little XP, so a long chain is often slower than the quests around it. The Grey prerequisites setting decides how that is weighed. Prefer chains (the default) counts a chain at one and a half times its value, so a nearby chain makes the route even when it is a little slower. Only when faster takes a chain only when it levels you as fast as anything else. Off turns it off. `/ws diag` shows how many chains were found and how many made the route.

## Extra stops and leveling helpers

- Kill XP counts. Quests that make you kill things are worth the quest XP plus the kills, and rested XP doubles the kill part until it runs out.
- At even levels, a stop at your class trainer is added where it costs the least time.
- Turn on Class training first (Settings, Extra stops; off by default) to train before anything else when training is due, however far the trainer is on your continent. The quests after it are chosen and ordered from the trainer. Training you missed at an even level still counts at the odd level after it. Only a timed quest with its clock running goes ahead of it.
- When your bags are nearly full or your gear is nearly broken, a vendor or repair stop is added.
- Accepts and turn-ins close together are walked in the shortest order, from where you come in towards where you go next. Quest givers you are next to anyway are taken along instead of being left for a later trip, as long as your quest log has room.
- When your last bag slot fills, a SELL card takes the front of the route and points to the closest merchant, at any distance; the route picks up again after the visit. Quivers and other special bags do not count as free space. Right-click the card to skip it until a slot has been free again, or turn it off with "Sell card when bags are full".
- A session length (`/ws session <minutes>`) plans exactly that long, with everything handed in, and ends at an innkeeper so you log out rested.
- Quests in your log whose reward is a gear upgrade (rated for your spec, see Gear) rank higher and say "Gear upgrade".
- With Herbalism or Mining, the step card lists nodes near the next steps ("Along the way: 3 Copper Vein"). Waystride never detours for them.
- In a group, the Group tab shows which quests your party shares, and what party members with Waystride are doing (see Party).

## Professions

The Professions tab (`/ws professions`) shows your professions and skill, what to learn, and what training is due.

Recommendations depend on the character. While leveling, two gathering professions pay for training, mounts and gear (Skinning and Mining, or Herbalism and Mining for cloth wearers), with your class's crafting pair as the alternative (Skinning and Leatherworking for hunters, rogues, druids and shamans; Mining and Blacksmithing for warriors and paladins; Tailoring and Enchanting for cloth wearers). Hardcore recommends Herbalism and Alchemy for healing, Free Action and Swiftness potions. At level 60 it recommends your class's crafting pair. First Aid is always recommended (essential in hardcore), Cooking for stat food, and Fishing as an option. Crafting professions that still owe Legacy Points on your account are listed too.

When a profession is within 10 points of its rank cap and you are high enough for the next rank (Journeyman at 10, Expert at 20, Artisan at 35), the route adds a stop at a trainer who teaches that rank: "Expert Alchemist" for Expert Alchemy, "Mining Trainer" for Mining, and so on. From level 5 it also adds stops to learn First Aid and Cooking if you have not. Expert and Artisan First Aid, Cooking and Fishing come from a book or quest, so the tab says so instead of sending you to a trainer.

## Shopping

Waystride keeps you supplied: food, water for mana users, arrows or bullets for hunters (matching your ranged weapon), food your hunter pet eats (from QuestieDB's pet diets), and class reagents (Flash Powder, Rune of Teleportation, Arcane Powder, Holy Candle, Symbol of Divinity, Ankh, Maple Seed) once you have the spell that uses them. When something drops below a quarter of its target, the route adds a stop at the right kind of vendor ("Food & Drink", "Baker", "Bowyer", "Gunsmith", "Reagent Vendor" and so on).

At any merchant it sells grey items, repairs, and buys back up to your targets, picking the best version for your level (Freshly Baked Bread at level 10, not Tough Hunk of Bread), without spending more than 25% of the gold you carry (a setting). A small panel beside the merchant window says what it did and lists gear upgrades sold there that your class should wear, each with a Buy button. Upgrades are never bought for you.

Extra stops (training, learning, restocks) only join the route when they add 7 minutes or less; class training and running out of something completely get twice as long, and class training has no limit with Class training first on. Anything further away waits in the Professions tab until you are closer.

## Info window

Info in the step list's menu, or `/ws info`, opens five tabs: Why (the current step's XP, time, chain value, upgrade and danger reasons), Dungeons, Forecast (time to your next level, where you will ding, rested XP, how accurate the route's estimates have been, your pace), Group and Log.

## Auto questing

Waystride accepts and turns in quests for you when you talk to a quest giver. Hold Shift while talking to them to do it yourself, or turn it off in settings (`/ws auto off`).

It only accepts quests Waystride would do for this character: not grey, not too high, not another race's or class's, not PvP unless you include PvP, and in hardcore not above the danger ceiling. Turn off "Only quests Waystride would do" to accept everything. Quests Waystride does not know yet (new Forever content missing from QuestieDB) are accepted in normal mode and left to you in hardcore, as are escort and ambush quests. Shared quests from party members are never accepted for you.

It hands in completed quests, but never when handing in costs gold. When there are several rewards, "Best for my spec" takes the best gear upgrade for your class and spec (see Gear), otherwise the reward that sells for most among those you can wear (any of them when you can wear none). An upgrade is gear you can use right now that rates higher than what you wear. A trinket's effect cannot be rated, so a trinket only counts as an upgrade when a trinket slot is empty. A stack counts at the price of the whole stack. "Most gold" always takes the most valuable, and "Let me choose" leaves every choice to you and says in chat which one rates best (`/ws reward upgrade`, `value` or `ask`).

## Gear

Waystride rates gear by what its stats are worth to your spec while leveling: one point is about one point of your main stat. The rating shows on item tooltips with the difference to what you wear, and decides quest rewards, the "Gear upgrade" note and the vendor upgrade list. The spec is the talent tree with the most points, or your class's usual leveling spec until then; choose another in settings or with `/ws gear <spec>`.

Gear in the step list's menu (or `/ws gear`) opens the gear window; the green number on the menu button counts the upgrades in your bags. Each slot shows what you wear, its rating, and the best upgrade you carry with an Equip button. Hover an icon to see which stats make up the rating. "Equip upgrades" puts on every soulbound upgrade at once. An item that would bind to you has its own Equip button, and the game asks before binding. The spec and auto-equip are picked at the top.

The weights are estimates for solo leveling, not simulation results. Weapons are weighed as a pair, so a two-hander has to beat main hand and off hand together. Procs, "Use:" effects, set bonuses, enchants and weapon speed are not counted. While the game has no stats for an item yet, item level decides (3 or more levels is an upgrade).

Auto-equip is off by default. "Quest rewards" puts on better gear that quests gave you, "Best in my bags" any better soulbound gear you carry (`/ws gear equip off`, `quest` or `all`). It waits until you are out of combat and away from merchants, the bank, mail, trades and auctions. It never binds an item to you or ends its trade time (it tells you about the upgrade once instead), fills only empty trinket slots, keeps a tank's shield and a rogue's dagger, does not swap a hunter between bows and guns, and leaves weapons alone while you hold a fishing pole. What you take off for something weaker stays off; `/ws gear reset` allows it again. If another addon also equips gear for you, use only one of them.

### Gear finder

"Find upgrades" in the gear window (or `/ws gear find`, or the step list's menu) lists the upgrades you could get now, the biggest first: quest rewards, dungeon drops, vendor items, and drops of rare and elite mobs. Click a slot's icon in the gear window to see only that slot. The buttons at the top leave out a kind of source.

- Only what is within reach is listed: quests you can take now or after up to 4 earlier ones, dungeons and mobs for your level, vendors of your side. Hardcore leaves out elites, and dungeons unless you allow them.
- Go puts the item at the front of your route. For a quest reward that is the quest and what leads to it, even far away; for a vendor or a mob a stop; for a dungeon its quests and entrance. When you hand the quest in, that reward is picked for you if quest rewards go by your spec. Stop, or getting the item, brings your normal route back.
- Item sources come from QuestieDB. It does not know drop chances, so a drop can take many tries. Vendor prices are estimates. Items with random stats ("of the Bear") rate lower than they may turn out, and trinkets show only while a trinket slot is empty.

The search runs in the background after login, level-ups and turn-ins, and lets the route favor quests that reward an upgrade. "Find gear upgrades" in settings limits it to while the window is open.

## Slow spots, your own speed and rested XP

**Slow spots.** An objective can go far slower than it should: other players farm it, the mobs are gone, or the drops do not come. After at least four minutes on the spot with little to show for it, the step card gets a "Come back later" button. The quest, and others with objectives at the same place, then wait 20 minutes while you do the next thing in the route. Right-click the button to keep at it. `/ws undefer all` brings everything back early. "When a spot goes nowhere" in settings can make this automatic, or turn it off.

**Your own speed.** Waystride times each step: the way there, and the work on the spot. Travel, kills, item drops and things to pick up are each compared with the plan. After five steps of a kind, routes are planned with your real speed, so a character that kills slowly gets fewer kill quests. Time away, dead, on a flight or in a dungeon does not count. `/ws speed` shows what was measured, `/ws speed reset` starts over.

**Rested XP.** Rested XP doubles what kills give, and does nothing for turn-ins. The planner gives kill quests that bonus only for as much rested XP as you have, so they come up while you are rested. The step card says when kills give double.

## Level-ups and logging out

**Level-ups.** From the XP of turn-ins and kills, Waystride works out at which step you reach the next level, and says so on that step's card. When the new level brings spells, the visit to your class trainer is already in the route for after it, if it costs less than eight minutes. When handing in a quest a little earlier gets you the level before a town where quests open up, the route does that. "Time level-ups" in settings turns it off.

**Logging out.** Pick "Log out in 20 minutes" in the menu, or type `/ws logout 30`. The route then only holds what still fits, and ends at an inn: one that is quick to reach and has quests around it for next time. When your Hearthstone is ready by then and your own inn is as good, it says to use that, because it recharges while you are away. If you usually play for the same time, set "Session length" in settings instead. Right-click the log-out step to play on.

## Items for later quests

Some quests ask for things you can already pick up or buy now. Waystride looks at the quests up to five levels ahead that this character can expect to do. When you first carry an item one of them needs, chat says so, and its tooltip shows "Keep 5: for ...". Grey items that a quest wants are not sold as junk. When a merchant next to your current step sells something for a coming quest, the step card says so, and the list beside the merchant window has a button to buy it. Nothing is bought without your click. When the data does not say how many a quest needs, no number is shown and the button buys one. "Items for later quests" in settings turns this off.

## After a death

In normal mode, once you release, the step card compares running back to your body with the spirit healer. The healer costs durability and, above level 10, up to ten minutes of resurrection sickness. You can still travel, hand in and pick up quests while sick, so the healer wins when there is enough of that to do near the graveyard and the run is long. While you are sick, the route puts those steps first. When you die twice at one spot, the card offers to come back to that quest later. Right-click the card to hide it. "Advice after a death" in settings turns this off. The sickness times are the Classic ones. In hardcore there is nothing to compare, so it stays quiet.

## Farming routes

"Farm herbs, ore, skins, fish, cloth or items" in the mode button's menu, "Farming" in the step list's menu, or `/ws farm`. Pick herbs, ore, both, chests, skins, fish, a cloth or a leather, or type a name: a herb, ore or fish ("tin"), or the full name of an item that mobs drop. The window lists the best zones for your level, with the spots, the length of a lap and how far away it is. Go turns the loop into your route; it starts at the nearest stop and goes round until you stop farming.

- Choose what to gather: the "Herbs", "Ore", "Skins" and "Fish" lists in the window have a tick for each herb, each kind of vein, each leather and each fish, with All and None. Everything is ticked to begin with, and the choice is saved per character. Herbs, Ore, Both, Skins and Fish then look for ticked ones only; a name you type, or a leather icon, ignores the lists. A loop you already started keeps what was ticked then, until you press Go again.
- Herbs and ore need the profession, and only nodes your skill can gather count. Nodes near your skill rank higher. No recipes or skill-up plans: other addons do that well.
- Skins need Skinning, and only beasts your skill can skin count; those near your skill rank higher. Pick a leather to go by the level of the beast: light to about 16, medium to 27, heavy to 38, thick to 49, then rugged. Neutral animals such as boars and kodos are included. Animals that may not be skinnable, such as plainstriders and bats, are left out.
- Fish needs Fishing. You get a quiet place at the water and stay there until you stop; the skip button shows another place in the zone, and "mobs close by" marks the busier ones. Zones your skill cannot fish are left out, and the list shows the skill at which no fish get away. If you only want fish that have pools, it makes a round of the pools instead where enough are known: QuestieDB has few, but the ones GatherMate2 has noted on your travels count too. Which fish bite where is general knowledge of the original game, so Forever may differ in places.
- Cloth comes from humanoids of the right level: linen to about 16, wool to 27, silk to 40, mageweave to 50, then runecloth. Timbermaw are left out, since killing them costs reputation. Loops keep to mobs you can take on, a level below you or lower in hardcore. Elites are left out.
- Herb and ore stops are done once you get there; mob stops after a while, longer where there are more of them. The skip button goes to the next stop.
- A number after the name is how many you want ("wool 40"): farming ends when you have them. Otherwise "Stop farming" brings your normal route back.
- The spots are QuestieDB's spawn points. Only some are up at any time, and some are in caves or on cliffs the data does not show.

## Pet skill route (hunters)

With the Houndmaster addon (0.7 or newer), Waystride can guide you through taming beasts for a while to learn skills for your own pets. "Learn pet skills" in the step list's menu, or `/ws tame`, opens Houndmaster's window: tick pet families and skills, then Start. `/ws tame stop` ends it.

- Houndmaster decides what to learn and which beasts teach it, and notices when a rank is learned. Waystride supplies travel times and the nearest stable master, puts it all in your route, and points the arrow and target button at each beast.
- The steps: your own pet into the stable, tame a beast, fight with it until it has taught you its ranks, abandon it, the next one, then your own pet back and teach. Never abandon your own pet.
- Beasts are at or below your level (two levels below in hardcore) and outside the other faction's starting zones.
- Skip leaves out a beast and finds another for its skills. Picking another mode sets the route aside; "Back to the pet skill route" in the mode button's menu resumes it.
- The pet catch-up grind ignores a beast you keep only to learn from.

## Turn-in run

Turn-in run in the step list's menu (or `/ws turnin`) plans the fastest trip to hand in every completed quest in your log, using flights, rides and your Hearthstone. It ends by itself when everything is handed in. Pick it again to stop early.

## Target button

A second button beside the step list targets what the current step is about: the quest giver, the mobs to kill, or the mobs that drop the item. It works in combat; bind a key to it under Key Bindings > AddOns > Waystride. During a fight it keeps the names it had when the fight started, and only drops a living target for one of those. Turn on "Mark the mob with a skull" in settings to have it set a raid marker too.

## Party

When party members also have Waystride, you see each other's progress: the step card says "Party: Mira 5/8", and turns orange at a turn-in someone is not ready for. The Group tab in the info window lists everyone with their level and number of quests. "Share with your party" in settings turns this off. Messages go to your party only and hold your level, mode, quest progress and, when you lead, your route. Raids are left out.

To level on one route, one player picks "Lead the party's route" in the step list's menu (or `/ws party lead`). The others get a question and follow only when they say yes. A follower's route has the leader's quests in the leader's order, with these differences:

- Steps the follower still needs are added, and steps they have done are left out.
- Their own mode, danger, elite and PvP settings still decide. Quests they cannot do stay out, and the leader sees which ones in the Group tab.
- Their own quests come along when they add no more than 2 minutes of travel.
- When nothing in the leader's route is for them, their own route goes on.

The leader's planner favors quests that followers can do or already have. `/ws party stop` ends leading or following, and so does leaving the party.

## Pace

`/ws pace`, or the step list's menu, shows how fast you really level: XP per hour this session and over the last half hour, the time to the next level and to the level cap, and the last ten levels with their time, XP per hour and share from quests. Time while you are away does not count. The estimates go by about your last three hours of play, and by the route's own forecast until there are 30 minutes to go by.

Below that, what you earned in each route mode, compared with your average (higher levels give more XP per hour, so that is taken out). "Compare routes" plans a leveling route and a main quests route from where you stand and shows what each would give, without changing yours. Class quest chains are left out of it, since both modes take them however far they are. `/ws pace reset` starts the stats over.

## Hearthstone advice

When the route passes an inn and using your Hearthstone from there would save at least 5 minutes later on, a stop is added to set it ("Suggest an inn when it saves" in settings, 0 turns it off). It takes the cooldown and where the Hearthstone is set now into account.

An inn is also suggested when you will be questing around it: the route stays near it for at least 20 minutes and comes back to hand quests in, the stop adds at most 2 minutes, and your Hearthstone is set more than 10 minutes away. "Suggest an inn where you quest" in settings turns this off.

Setting it is always your click. Right-click the card to leave that inn out.

## Quest log cleanup

`/ws questlog`, or the step list's menu, lists the quests in your log that only take up space: failed ones, grey ones, and ones you cannot do now, each with the reason. Every quest has its own Drop button, which asks before anything is dropped. Finished quests, class quests and quests you chose to wait on are never listed. When your log is nearly full, one line in chat reminds you.

## Route line

A line on the world map joins the numbered pins in route order, starting from where you stand. While Shortest Path Forever draws the way to the first stops itself, the pins and the line carry on after those.

## New flight paths

When the route passes a flight master you do not know, a stop is added to learn the path, as long as it costs at most 2 extra minutes ("Learn flight paths within" in settings, 0 turns it off). Flight paths you learned before installing Waystride count as unknown until you open a flight map on that continent once. Right-click the card to leave one out.

## Sounds

Short sounds tell you when an objective is done, when a quest with High or Deadly danger comes up, and when your bags are full. Each has its own switch in settings.

## Quest item button

When the current step's quest has a usable item, a button for it appears beside the step list. It works in combat. Bind a key to it under Key Bindings > AddOns > Waystride. Because of the game's combat rules, the button only moves or changes outside combat.

## World map pins

Numbered pins mark the next steps on the world map. They are skipped while Shortest Path Forever draws the route, since it pins the stops itself.

## Harvester

QuestieDB is still catching up on Forever's new content, so Waystride records what you actually see in game and uses it to correct the database:

- Where each quest is picked up and turned in, and the NPC involved
- Where objectives actually progress
- The XP you actually received at each level
- How long quests take you, your average time per objective (per character too), and each objective's own pace, which captures real drop rates
- How accurate the route's time estimates have been
- Near-deaths and deaths, with the quest and place
- Which flight masters this character knows

Recorded data overrides QuestieDB for the same quest. Forever quests missing from QuestieDB become plannable once any character on your account has picked one up. Harvested data is account-wide (`WaystrideHarvest` in SavedVariables), so every character benefits from what the others have done. `/ws harvest` shows totals. `/ws export` gives you a text block to share; `/ws import` merges someone else's (your own observations win where both have a value).

## Commands

| Command | Effect |
| --- | --- |
| `/ws` | Show or hide the step list |
| `/ws config` | Open the settings window |
| `/ws info` or `/ws info dungeons` | Open the info window (tabs: why, dungeons, forecast, group, log) |
| `/ws prepare <key>` or `/ws prepare off` | Pick up a dungeon's quests on the way to it |
| `/ws session <minutes>` | Plan a session that ends at an inn (0 turns it off) |
| `/ws danger <questId>` | Show a quest's danger and why |
| `/ws focus [here, zone, quest or off]` | Base the route on a zone or one quest for a while |
| `/ws holidays [on or off]` | Which holiday events are on; turn holiday quests in the route on or off |
| `/ws pause`, `/ws resume` (or the pause button in the header, or a key binding) | Turn the guidance off for a while: no arrow, waypoints, map pins or quest item button, no automatic quest accept, turn-in, flights or vendor actions, no prompts. The route stays visible, dimmed, and keeps updating. A reload resumes it |
| `/ws report` | The current step and the next ones with quest IDs, why the step was picked, your quest log with progress, and the diagnosis, in a window ready to copy for a bug report |
| `/ws diag` (opens a window you can copy from with Ctrl+C; `/ws diag chat` prints to chat) | Why quests are being turned away at your level (also saved for bug reports) |
| `/ws legacy` | Legacy perk recommendations and the challenges to unlock next |
| `/ws professions` | Profession recommendations, training due and supplies |
| `/ws pvp on` or `off` | Include or avoid PvP quests, challenges and perks |
| `/ws cleanup here` or `/ws cleanup <zone>` | Route every quest left in a zone; `/ws cleanup` opens the Cleanup tab |
| `/ws cleanup off` | Back to leveling |
| `/ws cleanup elite on` or `off` | Include elite quests in the cleanup |
| `/ws cleanup dungeon on` or `off` | Include dungeon and raid quests in the cleanup (`group` sets both) |
| `/ws main on` or `off` | Main quests first, side quests on the way; `/ws main` lists this zone's main quests |
| `/ws completionist on`, `off`, `level`, `history` or `near` | Finish every quest zone by zone, coming back for dangerous ones; `/ws completionist` shows progress |
| `/ws explore here` or `/ws explore <zone>` | Uncover every map area of a zone, for Legacy |
| `/ws explore list` | Zones with areas left to explore |
| `/ws explore off` | Back to leveling |
| `/ws profile` or `/ws profile list` | Profiles and which characters use them |
| `/ws profile use <name>` | Switch this character to another profile (shared) |
| `/ws profile copy <name>` | Copy another profile's settings into this character's |
| `/ws profile new <name>` | New profile from your current settings |
| `/ws profile reset` / `delete <name>` | Reset this profile, or delete one no other character uses |
| `/ws addons` | Status of the recommended addons |
| `/ws addons warn on` or `off` | The login note about missing recommended addons |
| `/ws addons ignore <spf or legacy> [off]` | Leave one addon out of the note, or bring it back |
| `/ws defer [level]` | Wait on the current step's quest until a safer level |
| `/ws undefer [id or all]` | Bring deferred quests back |
| `/ws kills` | Show or hide the kills to level panel; `lock`, `unlock` and `reset` for its position |
| `/ws pet` | Your pet's level, how far behind it is and the best grind spot for it |
| `/ws pet first`, `info` or `off` | Grind step first, a note only, or no pet catch-up |
| `/ws export`, `/ws import` | Share harvested data |
| `/ws steps <n>` | How many upcoming steps to list (0 to 12) |
| `/ws mode normal` or `/ws mode hardcore` | Set this character's mode |
| `/ws lead <n>` | Hardcore: how many levels below you a quest must be |
| `/ws hcfree <n>` | Hardcore: skip the level lead up to level n (default 6, 0 turns it off) |
| `/ws hczones <n>` | Hardcore: quests more than n zones away give way to grinding nearby (default 2, 0 off) |
| `/ws above <n>` | Normal: how many levels above you a quest may be |
| `/ws elite on` or `off`, `/ws dungeon on` or `off` | Include elite or dungeon quests (applies to the current mode) |
| `/ws horizon <minutes>` | How far ahead to plan (default 45) |
| `/ws arrow auto` or `spf`, `tomtom`, `blizzard`, `own`, `off` | Choose navigation |
| `/ws autoflight on` or `off` | Take the best flight automatically at flight masters |
| `/ws turnin` | Start or stop a turn-in run |
| `/ws auto on` or `off` | Accept and turn in quests automatically |
| `/ws reward upgrade`, `value` or `ask` | How to pick among quest rewards |
| `/ws gear` | Open the gear window |
| `/ws gear list` | The same in chat |
| `/ws gear <spec>` or `/ws gear auto` | Rate gear for a spec, or go by your talents |
| `/ws gear equip off`, `quest` or `all`, `/ws gear reset` | Auto-equip; allow items you took off again |
| `/ws replan` (or Replan in the step list's menu) | Rebuild now |
| `/ws skip <questId>`, `/ws unskip <questId>` or `/ws unskip all` | Skip or restore a quest |
| `/ws why <questId>` | Explain why a quest is or is not in the route |
| `/ws harvest` | Show harvested data totals |

## Tests

`tests/run.lua` runs offline against a stubbed client and a small hand-made quest set:

    lua5.1 tests/run.lua

`tests/real.lua` runs the planner against the real QuestieDB Forever data through QuestieDB's own offline emulator. Clone QuestieDB next to this folder, then:

    cd ../QuestieDB && lua5.1 ../Waystride/tests/real.lua ../Waystride

The offline tests use fake map geometry, so routes that cross zones look different in game.

## Not yet verified in game

Confirmed in game so far: TomTom, the Shortest Path Forever handoff, the 40-quest log limit, gathering notes, and hunter pet levels and XP. These parts still need a live check on the Forever client:

- `C_QuestLog.GetTrivialRange` return values
- Auto flight after the 1.0.2 fix (1.0.1 and earlier stopped with an error whenever a flight map opened), flight master capture through `C_TaxiMap.GetAllTaxiNodes`, and `TakeTaxiNode` being allowed for addons on Forever
- The quest item button's position next to a scaled or moved step list
- Waypoint UI together with Shortest Path Forever: reported not working. `/ws diag` has a Nav line to narrow it down
- Gear: talent points through `C_Traits.GetGroupCurrencyInfo`, stats through `C_Item.GetItemStats`, and equipping with `EquipCursorItem`
- Reward checks (`GetNumQuestLogChoices` and `GetQuestLogItemLink` after selecting a quest) and profession detection
- Kill XP measured from `PLAYER_XP_UPDATE`, with turn-ins told apart by the XP that `QUEST_TURNED_IN` reports
- Quest timers through `C_QuestLog.GetQuestTimers`, with `C_QuestLog.GetTimeAllowed` as a fallback
- Rest warnings on Forever: the client hides health and mana numbers from addons even out of combat, so the card now shows REST: HEALTH and REST: MANA labels that the game fades in from its own percentages through a step curve (`UnitHealthPercent` and `UnitPowerPercent` with `C_CurveUtil`). Whether the client accepts that hidden value as a label's alpha is not confirmed; `/ws diag` says whether it did
- Auto questing on Forever's gossip and quest frames (`C_GossipInfo` with quest IDs, `AcceptQuest`, `CompleteQuest`, `GetQuestReward`); Questie's own Forever auto questing was also still pending validation
- Skill reading through `C_SkillInfo` (field names `rank`, `maxRank` and `skillID`), and Classic's rank levels (10, 20, 35) on Forever
- Merchant calls (`C_MerchantFrame.GetItemInfo` or `GetMerchantItemInfo`, `BuyMerchantItem`, `C_Container.UseContainerItem` for selling) and the vendor item IDs, which are Classic's
- Zone exploration: that the map overlay keys from `C_MapExplorationInfo.GetExploredMapTextures` match the bundled data on the live client (Legacy Forever reads them the same way), and that `MAP_EXPLORATION_UPDATED` fires when an area is uncovered (entering a new subzone also steps the route on)
- Legacy challenge reading (`GetAchievementInfo` with `C_Traits.GetTraitCurrencyForAchievement` and currency 4225, as Legacy Forever does) and the challenge categories, which are matched by name
- Legacy perk values and gates, taken from published guides rather than the client
- Danger ignores mob abilities (casters, fleeing, calling for help), which the data does not have; near-death learning fills that in over time
- Whether the Midnight-era restrictions return secret values for the NPC and position calls the harvester makes outside combat (all of them are guarded)
- Objective counts are read from the client for quests in your log. For quests you have not accepted yet, they are parsed from QuestieDB's objective text, and that can be wrong

## License

Waystride is GPL-3.0. Travel, dungeon and trainer data comes from Leveling Advisor, OpenMap and Shortest Path Forever; see `NOTICE.md` for credits and licenses. `tools/import_travel.py` regenerates `Data/TravelData.lua` from a Leveling Advisor checkout.
