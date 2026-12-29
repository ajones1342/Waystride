# Waystride changelog

## Unreleased

- Quest rewards: with no upgrade among them, Waystride no longer takes gear you cannot wear (mail for a hunter below 40) just because it sells for more, as long as there is a reward you can wear.
- Fixed: early gear was often not seen as an upgrade. Bracers three times as good as the ones you wear were passed over because the gain was under half a point; a gain of a quarter or more now counts for small items too.
- Fixed: food, water, ammo and pet food could be bought twice at one merchant, when the game reported the merchant opening twice or another addon had just bought the same. Purchases still on their way to your bags now count.
- Pet skill route for hunters, together with the Houndmaster addon: which beasts to tame for a while to learn skills for your own pets, in the quickest order, with the stable stops. `/ws tame` or "Learn pet skills" in the menu.
- The list beside the merchant window is easier to read: each item has its own row with the reason below it and a Buy button, instead of a long label running over the edges.
- Farming: fishing. Pick Fish, or type a fish's name, for the best zones for your skill and a quiet place at the water, or a round of pools where enough are known (also those GatherMate2 has noted).
- Farming: choose which herbs, ore, leathers and fish to gather. Each profession has its own list of ticks in the farming window, saved per character.
- Fixed settings drawn on top of each other: "Sell card when bags are full" and "Mark the mob with a skull" shared a row with what follows them.
- Objective lines match the quest log. "Find Aamelia Windfield" no longer reads "Kill Aamelia Windfield": about a third of the creature objectives are talking to, finding, freeing or inspecting someone, and now have their own wording, icon, time estimate and no kill XP. For quests you have, the line uses the quest log's own words. Each line's progress now belongs to the right objective when the game lists them in another order than the data, and optional objectives get no step.
- Quest rewards: "Best for my spec" now always picks one. It takes the best upgrade your class can use right now, and otherwise the reward that sells for most. It used to leave the choice to you when a trinket could not be rated or a reward was still loading; it now waits up to three seconds for that. Stacks count at the price of the whole stack.
- Fixed exploration steps that did not count as discovered. 99 of the 547 points lay outside the area they stood for, in Eastern Plaguelands nearly all of them; they now come from the areas' real outlines. A step ends when the game shows the area as uncovered, checked every second, and areas you uncover in passing leave the route. If a spot uncovers nothing, the arrow tries up to three more in the same area, then leaves it out until you reload.
- Legacy exploration detours no longer end just because you came within 40 yards, skip areas this character has uncovered, and can be right-clicked away.
- Slow spots: when an objective goes far slower than it should, because others farm it, the mobs are gone or the drops do not come, the step card offers "Come back later". The quest waits 20 minutes while you do the next thing. "When a spot goes nowhere" in settings can also do it by itself, or turn it off.
- Your own speed: Waystride times how this character travels, kills, collects and picks things up, and plans with that after a few steps of each. `/ws speed` shows it. "Plan with my measured speed" in settings turns it off.
- Rested XP is now counted once for the whole route instead of for every quest, so kill quests come first while you are rested and lose the bonus once it is used up.
- Danger on the way (hardcore by default): walks past mobs well above your level, elites, the other side's guards and places where you died or nearly did cost extra when the route is planned, so it takes the safer order and way. The step card names what is ahead, and Waystride's arrow bends around a camp when that clearly helps. "Avoid danger on the way" in settings: Hardcore, Always or Off. Safer routes can hold a little less XP.
- Level-ups at the right time: Waystride works out where the route levels you up and says so on that step's card. The visit to your class trainer is planned ahead for right after it, and a quest is handed in a little earlier when that gets you the level before a town with new quests. "Time level-ups" in settings turns it off.
- Logging out: "Log out in 20 minutes" in the menu, or `/ws logout 30`, ends the route at an inn when the time is up. It picks one that is quick to reach and has quests around it for next time, or your Hearthstone when that is as good, since it recharges while you are away.
- Fixed: the session length setting started over with every new route, and quests in your log, class quests and extra stops could run far past it. It now counts the time you have played and only holds what still fits. Right-click the log-out step to play on.
- Items for later quests: item tooltips and chat tell you to keep what a quest up to five levels ahead needs, and grey ones are no longer sold. In town, the step card and the list beside the merchant say what to buy there for a coming quest. "Items for later quests" in settings turns it off.
- After a death in normal mode, the step card says whether running back to your body or the spirit healer gets you further, with sickness and repairs counted. While you have resurrection sickness, hand-ins and pickups come first. When you die twice at one spot, the card offers to come back to that quest later. "Advice after a death" in settings turns it off.
- `/ws why` also takes a quest's name, or part of it.
- Fixed: repeatable hand-in quests (Warsong Scout Update) were routed without the item they take, and again after they were done. They now join only while you carry it, and the step card says which bundle to open when it is still packed.
- Inn suggestions where you quest: a stop to set your Hearthstone at an inn on the way when the route keeps you around it and your Hearthstone is set far away. On by default, "Suggest an inn where you quest" in settings turns it off.
- Farming routes ("Farming" in the menus or `/ws farm`): loops for herbs, ore, chests, skins, cloth, or an item that mobs drop. Pick what to farm, see the best zones for your level and skill, and Go makes the loop your route, lap after lap. "wool 40" stops once you have 40.
- Gear finder ("Find upgrades" in the gear window, the menu or `/ws gear find`): upgrades you could go and get now from quests, dungeons, vendors and rare mobs, rated for your spec, the biggest first. Go puts one at the front of your route, with the quests that lead to it. Filter by slot and source.
- Quests you have not picked up yet count as a gear upgrade too when a reward beats what you wear, so the route favors them and the step card says so. "Find gear upgrades" in settings turns this off.
- Fixed: a lead-in quest ("go and see so-and-so") could be routed after the quest it leads to, when it is no longer offered. It now comes first, or is left out when that is not worth it.
- Party sync: party members who also have Waystride see each other's quest progress on the step card and in the Info window's Group tab. On by default, "Share with your party" in settings turns it off. Nothing leaves your party, and nothing is sent in raids.
- Shared route: one player leads (menu, Group tab or `/ws party lead`), the others are asked whether to follow. Followers do the leader's quests in the leader's order, plus the steps only they still need. Quests a follower cannot do stay out of their route, and the leader's planner favors quests everyone can do.
- Pace window (`/ws pace` or the menu): measured XP per hour, time per level, time left to the level cap, and what you earned in each route mode. "Compare routes" shows what leveling and main quests mode would each give from here.
- Hearthstone advice: a stop to set your Hearthstone at an inn on the way when that saves at least 5 minutes later. Change the limit in settings, 0 turns it off.
- Quest log cleanup (`/ws questlog` or the menu): lists failed, grey and stuck quests with a Drop button each. Nothing is dropped without your click and a yes.
- Route line: a line on the world map joins the numbered pins in route order. With Shortest Path Forever, pins and line carry on after the stops it draws.
- Map pins stay on their exact spot when the map is zoomed.
- A Hearthstone set somewhere else while Waystride was off no longer leaves the old spot in the route.
- Target button beside the step list, with a key binding: targets the current step's mob or quest giver, also in combat. It can mark the mob with a skull (off by default).
- New flight paths: a stop at a flight master you do not know when the route passes within 2 minutes of one. Change the limit in settings, 0 turns it off.
- Sound cues for a finished objective, a dangerous quest coming up and full bags, each with its own switch.
- Gear ratings: items are rated by what their stats are worth to your class and spec while leveling. Item tooltips show the rating and how it compares with what you wear. The spec comes from your talents, or pick it yourself. Weapons are weighed as a pair, so a two-hander has to beat both hands.
- Gear window: every slot with its rating, the best upgrade in your bags and an Equip button, plus the spec, auto-equip and your total rating. Hover an icon to see which stats make up the rating. Open it from the step list's menu, or with `/ws gear`. A green number on the menu button counts the upgrades you carry.
- Simpler bar on the step list: the route mode, the route's time, pause and one menu button. Click the mode to change it. Replan, turn-in run, gear, info, hide upcoming steps and settings are in the menu; right-click it for settings. XP per hour moved to the XP bar's tooltip. Long text is cut off instead of running under the buttons.
- Quest rewards, the "Gear upgrade" note and vendor upgrades now go by that rating instead of item level. "Let me choose" says in chat which reward rates best. A trinket whose effect cannot be rated is left to you when nothing else is an upgrade.
- Auto-equip (off by default, settings or `/ws gear equip quest` or `all`): puts on better quest rewards, or any better soulbound gear in your bags, when you are out of combat. It never binds an item to you, and leaves off what you take off for something weaker.
- New route mode, Main quests: quests that lead to a higher level zone, each zone's highest XP quests and the quests that unlock them set the route, and side quests on the way fill the gaps. The step card says "Main quest" with the reason, or "Side quest". Pick Leveling, Main quests or Completionist by clicking the mode on the step list, in settings ("Route mode", which replaces the completionist checkbox) or with `/ws main on`. "Main quests: side quest detour" sets how far a side quest may take you out of your way. Quests and zones above your level wait while side quests or grinding fill in, the route is planned again when you go somewhere else, and each character gets its own variation.
- Completionist mode (settings, the focus menu or `/ws completionist on`; per character, off by default): finish every quest in a zone, grey ones too, uncover its map, then move to the next zone on its own. Quests that are too dangerous at your level wait, and the route comes back for them once they are safer. Elite, dungeon and holiday quests join with their own toggles. Zone order setting: your old zones first (default), every zone under your level from the lowest up (quests for your race and class, plus unexplored map areas for Legacy), or the best one nearby.
- Quest hubs: accepts and turn-ins close together are walked in the shortest order, also after a turn-in opens new quests, and a quest giver you are next to is no longer left for a later trip.
- Sell card: when your last bag slot fills, the closest merchant becomes the next step (on by default, "Sell card when bags are full").
- Fixed: empty quiver and ammo pouch slots counted as free bag space, so hunters got no vendor stop with full bags.
- Fixed: during a zone cleanup, quests already in the route counted as done until the next plan, so `/ws why` could call them completed.
- New setting, Class training first (Extra stops, off by default): when class training is due, the trainer is the first stop on the route, at any distance on your continent, and the rest of the route is planned from there. Training missed at an even level still counts at the odd level after it.

## 1.60.1-1

First CurseForge release. Version numbers now follow the WoW Forever client: client version, then the release number for it.

- `/ws addons` lists required, recommended and optional addons with their status and CurseForge links.

Also in this release (it was 1.5.2 in testing):

- Hardcore stays close to home. A quest more than 2 zones away now gives way to grinding near you, and the card says why. Change the limit with the "Hardcore: farthest quest, in zones" setting or `/ws hczones <n>`; 0 turns it off. Quests in your log, class chain quests and a focus you chose are never left out.
- Grind spots now include Forever's own creatures (Zephras Isle and other new zones). Before, the grind finder skipped them.

## 1.5.1

- A finished quest in your log always gets its turn-in, in every mode.
- Hardcore: in your race's own starting zone the quest level cap is your level instead of the level lead. Hardcore Skyborne no longer get sent off Zephras Isle for level 5 quests.

## 1.5.0

- Settings are per character. Each character has its own profile, starting as a copy of the settings you had before. The Profiles... button in settings (or `/ws profile`) switches to, copies, creates, resets or deletes profiles. Characters on the same profile share it.

## 1.4.2

- Kills panel: notes wrap and the panel grows to fit them.
- Kills panel: a pet at your level shows "waits for you" instead of "kill a mob", or the kills to fill its bar if it still earns XP.

## 1.4.1

- At login, Waystride says when Shortest Path Forever or Legacy Forever is missing or turned off, with CurseForge links. `/ws addons` shows them in a window you can copy from. Turn the note off in settings or with `/ws addons warn off`, or for one addon with `/ws addons ignore <name>`.

## 1.4.0

- Zone exploration for Legacy completions: routes every map area of a zone you have not uncovered yet, in the shortest walk. From the focus menu, the Legacy tab or `/ws explore`.
- Zone cleanup from the focus menu, for any zone, grey ones included.
- Elite quests and dungeon/raid quests are now separate cleanup choices.

## 1.3.0

- Focus on a zone or a quest for a change of pace, from the new focus button in the header or `/ws focus`.

## 1.2.x

- Holiday event quests (opt-in), with level and date checks; the right version of each quest for WoW Forever.
- Pause button to turn guidance off for a while.
- Defer button on the step card for dangerous quests: "Wait until level N". Deferred quests come back at each level-up when the danger drops.

## 1.1.x

- Class chain focus (totem quests, druid forms and the like).
- Secondary profession rank-ups (opt-in): where to buy the Expert books.
- Items to pick up on the way for other quests, including crafting drops.
- Quest givers that turn out not to offer a quest are set aside.
- High-level quests in your log wait for your level in normal mode.
- Rest warnings work with the Midnight client's hidden health and mana.
- Copyable `/ws diag` window and `/ws report`.
- Kills to level panel for you and your pet, with pace.
- Zone cleanup for completionists.
- Replan button. Timed quests go first and show their timer.
- Hunter pet catch-up: grind spots where both you and your pet gain XP, quest mobs first.

## 1.0.0

- First release: dynamic routing from QuestieDB, hardcore mode, GPS arrow (Shortest Path Forever, TomTom, Waypoint UI or built in), auto flight, travel graph, danger ratings, Legacy perks, auto accept and turn-in, profession training and shopping, prerequisite chains.
