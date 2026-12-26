# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.9.0] - 2026-12-26

- **WoW: Forever dungeon and raid bosses.** The bosses of Forever's new dungeons (Hall of Thanes, Ruins of
  Lordaeron, Excavation Site: Wetlands, City of Dalaran, The Drowned City, Krol'dok Stronghold, Alcaz Prison,
  Blackmaw Hold, The Shaper's Terrace) and raids (Hyjal Summit, The Barrow Deeps) now have loot and are in the
  instance lists, and older bosses gain drops only Forever gave them. New source:
  [LibForeverLoot](https://github.com/Danpiel/LibForeverLoot).
- Where only a few kills are recorded, the chance is marked with `~` and the window says how many kills
  it rests on. An item known to drop at an unknown rate shows `?`; the chance filter never hides it.
- **Refreshed Forever drop chances** from Drop Tables and ForeverDB (2026-12-26): 2,125 creatures are now
  measured on Forever itself (was 1,152), over 198,000 looted corpses (was 69,000).

## [1.8.0] - 2026-12-13

- **Hide in combat** (Settings > General, off by default). The loot window and the item browser
  close when a fight starts and come back when it ends. While you fight, auto-show waits and chest
  tooltips get no lines; the keybind still opens the window, and a window you open or close during
  the fight is left as you had it.

## [1.7.1] - 2026-12-09

- **Fresher loot data.** On WoW: Forever, 1,152 creatures now show chances measured on Forever
  itself (up from 787), from 68,930 looted corpses; skinning chances were remeasured too. 48 more
  creatures have loot lists. The CMaNGOS data (Forever and TBC) is the 2026-12-09 build, and the
  Forever names, quest factions and never-implemented list come from ForeverDB's 2026-12-09 build.

## [1.7.0] - 2026-12-06

- **Chests, herbs and ore veins in tooltips** (WoW: Forever and TBC). Hovering a treasure chest, a
  herb or a mineral vein adds what it can give to its tooltip, likeliest first, with the chances from
  the CMaNGOS loot tables; press the loot keybind while hovering it to see the whole list in the loot
  window. Where one name stands for different chests in different places (a Battered Chest in Elwynn
  is not one in the Barrens), the one spawned nearest you is shown. On Forever this works in every
  client language. A setting turns the tooltip lines off.
- **The other faction's drops are hidden.** Items only the other faction can use (their races, or
  every quest that needs the item is the other faction's) are left out of loot lists and chest
  tooltips. On by default; Settings > General turns it off.

## [1.6.1] - 2026-12-05

- **Skinning now sits at the top of the loot window** when it is on, with the creature's loot under
  a "Loot" title of its own below it.

## [1.6.0] - 2026-12-05

- **WoW: Forever drop rates measured on Forever itself.** Wherever players have recorded at least 20
  looted corpses of a creature (788 creatures so far), its chances now come from those counts
  ([Drop Tables](https://github.com/valcheffnet/DropTables), which also gathers the Everloot and
  EG Link counts) instead of Vanilla's: 3,253 chances corrected, 1,286 drops added that Vanilla never
  had, 95 removed that never show up on Forever. The loot window says "measured on WoW: Forever over
  N kills" for those creatures. Quest items keep the database chance.
- **Creatures and items only Forever has.** 103 creatures that do not exist in Vanilla now have loot,
  named from [ForeverDB](https://github.com/foreverfraddons/forever-db).
- **Dungeons on Forever.** Inside instances the Forever client hides which creature you target (its
  id and its name), so targeting a dungeon mob showed nothing. The keybind and `/loot` now list every
  creature of the dungeon there, bosses first; click the one you are fighting.
- **Skinning.** Under a creature's loot, what skinning its corpse gives (herbalism, mining or
  engineering for the few creatures gathered that way), from the CMaNGOS skinning tables, and on
  Forever from skinning recorded there. On by default; a box in the loot window turns it off.
- **Hide done quests.** A new option (in the loot window and the settings, off by default) leaves out
  quest items once every quest that needs them is done. Repeatable quests never count as done.
- The full credits and licence notices of the Forever data ship in
  `WhatItDrops/Data/Forever/LICENSE-DATA.txt`.

## [1.5.5] - 2026-11-28

- **Fresher loot data for WoW: Forever and TBC.** Both databases are now built from the CMaNGOS
  projects' current release builds, which include every fix made since their last full dumps (the
  vanilla one Forever uses dated from 2023). For Forever this removes about 19,000 drops that were
  wrong, nearly all tiny-chance ores, stones, herbs, pearls and cards listed on ordinary creatures,
  plus loot on friendly NPCs and quest items that really come from objects (Jordan's Ore Shipment
  is in crates, not on the Mo'grosh ogres). About 21,000 chances were corrected and 4,400 drops added.
  TBC gets the smaller set of fixes made since August.

## [1.5.4] - 2026-11-24

- **Fixed: every key dead in combat while the loot window was open.** A check during one of these
  fights showed the loot window itself holding the keyboard with keys not passing through. The cause:
  giving a frame an OnKeyDown script (the Ctrl+C shortcut) switches its keyboard on by itself, with keys
  not passing through, so a loot window first opened during a fight swallowed every key until the fight
  ended. It is now switched straight back off, checked again whenever the window is shown, and switched
  off by the window itself if it is ever found on during a fight. The loot
  window now lets go of the keyboard the moment
  combat starts and does not take it again until the fight is over (the Ctrl+C shortcut waits until
  then), and a key capture left armed in the settings is dropped as combat starts. Neither can now be
  what blocks keys in a fight.
- **`/loot keycheck` and `/loot keywatch` find what is blocking the keyboard** (text boxes count only while
  they have focus). A frame that listens to
  the keyboard without passing keys on swallows every key, and in combat that cannot be undone until the
  fight ends. `/loot keycheck` lists such frames now; `/loot keywatch` (on/off, remembered) checks at the
  start of every fight and every ten seconds during it, and names each culprit in chat once per fight.
- **No more periodic FPS spikes with the windows closed.** The item-data events (which arrive in storms
  when bags open or the auction house scans), inspect replies and target changes are now only listened
  to while something needs them: an open window, item names still being collected, or auto-show being
  on. With everything closed WhatItDrops does no work at all. The `/loot keywatch` scan, which walks every
  frame in the UI, no longer makes garbage for each frame it looks at (about a third of the time, and
  none of the memory churn that set off garbage-collection stalls) and runs every ten seconds instead
  of every two.

## [1.5.3] - 2026-11-20

- **The keybind closes the window it opened.** Press the loot key (or the item browser key) again to
  close the window; with a new target the loot key shows that target instead. On by default; switch it
  off under Settings > Keybinds ("Keybind also closes the window"). Part of exported profiles.
- **The loot window no longer keeps hold of the keyboard.** Some players found that all input stopped
  while it was open. The window now takes keyboard input only while the mouse is over it (for the
  Ctrl+C shortcut), lets every other key through, and stops listening at once in combat if its keys
  would not pass through (the state that swallowed input, which cannot be repaired mid-fight). Moving
  the mouse off the window or closing it always gives the keyboard back. The item browser's Wowhead
  link for items with no droppers no longer focuses itself either (a focused box takes every key until
  Escape); click it, then Ctrl+C.

## [1.5.2] - 2026-11-16

- **Filter a creature's drops by chance, right in the loot window.** A **Chance [min] - [max] %** row
  sits above the two toggles: type a minimum and/or a maximum and press Enter. Drops below the
  minimum (rarer) or above the maximum (more common) are left out, so you can look at only the rare
  ones, only the sure things, or a band in between; the label lights up while a filter is on. The
  same two limits are sliders under Settings > General > Loot lookup. They apply to a creature's
  loot list (not to a player's gear, a quest's items or Encounter Journal bosses, which have no
  chances), keep each other in order, say so when they leave the list empty, and are part of
  exported profiles.
- **The Wowhead link on WoW: Forever now points at Wowhead's Forever database** (`/forever/`), not
  Classic Era's, since the two differ. Classic Era and the TBC and Retail clients are unchanged.

- **A round style for the quest log's "Loot Needed" button.** Settings > General > Quest log >
  Button style switches between the text button and a round one that looks like a minimap button: a
  gold ring around a dark disc with a little treasure chest (new `Chest.tga`, cut from the logo). It
  moves with Shift-drag like the text button, shares its remembered position, hides with the same
  switch, and the style is part of exported profiles.

## [1.5.1] - 2026-11-16

- **The quest log's "Loot Needed" button can be switched off or moved.** On WoW: Forever it could end
  up behind the quest log's own buttons and not be clickable. It now sits above its host's other
  controls, **Shift-drag** moves it anywhere (the spot is remembered), and Settings > General > Quest
  log has a switch to hide it altogether and a button to put it back. `/loot quest` opens the same view
  either way. The new switch is part of exported profiles.

## [1.5.0] - 2026-11-15

- **The loot window and browser now look like FlareUI by default.** A new **Flare** theme draws a dark
  window with bronze trim over Blizzard's Collections tile (Blizzard textures only, none of FlareUI's
  art), matching the settings window, and it is the default. Installs that still had the old default,
  Blizzard's dialog look, are moved to it once; pick Blizzard again under Settings > Appearance if you
  prefer it, and it stays. The window-theme row now has the swatches on a line of their own so five
  fit beside translated labels.
- **WoW: Forever now has its own Vanilla loot database.** It is generated from the CMaNGOS
  `classic-db` (Vanilla 1.12, GPL v3) with the same loot-resolving code as the TBC data, and the
  Forever client loads it through `WhatItDrops_Forever.toc` (plus an identical `_Camelot.toc`, the
  other suffix the client accepts) in the main addon and the five data packs, so each client parses
  only its own database; any client without its own TOC falls back to the TBC data as before.
  `/loot data` shows which database was loaded. The Forever set covers about 4,300 creatures,
  7,200 items and 280 dungeon and raid bosses.
- **The Classic data no longer uses LootCodex.** Drop chances, item and creature names, quality,
  the boss list and the quest-item flags are now generated entirely from the current CMaNGOS
  `tbc-db` (base dump `TBCDB_1.11.0`, GPL v3): the loot tables are resolved into plain chances
  (groups, references rolled several times, quest drops). The numbers are a server emulator's, not
  Wowhead measurements: on creatures both versions list, three quarters of the drop chances agree
  within 5 points and the median difference is zero, and the dungeon boss lists match. Creatures
  now carry their own drops first and zone-wide pool drops after them (only chances of 0.1% or
  more), about 360 more creatures have loot, and creatures that share a spawn point (and heroic
  versions) are filed under the right continent or instance. The README, the pack descriptions and
  the in-game source line no longer name LootCodex or Wowhead as the data source.
- **Profile export and import.** A new **Profile** page in the settings window (and `/wid export`,
  `/wid import`) turns your whole setup into one line of text, `WID1:...`, and restores it on
  another character or install. It covers every setting, the loot window, browser and settings
  window positions, the minimap button's angle, and your two keybinds. Imports are checked first
  (format, version, checksum, and every value's type and range), never run any code from the text,
  skip anything they don't recognise and say so, and ask for a second click before replacing your
  settings. Anything the profile leaves out goes back to its default.
- **Translations for every WoW client language:** Deutsch, Français, Español (España and
  México), Português (Brasil), Русский, 한국어, 简体中文, 繁體中文 and Italiano. All windows, settings,
  messages, tooltips and key-binding names are translated; gear slot names and the "Search" and
  "Settings" labels use the client's own words. Item names in the loot list now come from the game
  first, so they follow your language. Layouts were loosened for longer languages (labels stop short
  of their controls, buttons widen to fit).
- **Item and creature names in your language on non-English clients.** Searching items in the
  browser and the quest view (which matches a quest's "collect" objectives to items) now work in
  the client's language on Classic and WoW: Forever; before, both only understood English. The first
  search starts collecting the item names in the background (about 50 server requests a second,
  so a cold cache takes around ten minutes; quest items first; paused in combat), says how far it has got, refreshes the results as names arrive, and remembers
  them for next time (roughly 1 MB of saved variables for one language). Searching in English still
  works. Creature names are asked of the client one at a time as they appear (the browser's
  results, the loot window title) and the name of every creature you target is kept; where the client
  can't name a creature it stays English. English clients are untouched. `/loot names` shows what
  your client has given so far. Case-insensitive search now understands accented and Cyrillic
  capitals, not just A-Z.
- **The settings window now remembers where you left it**, like the loot window and browser do.

## [1.3.1] - 2026-10-20

Documentation only; the addon itself is unchanged.

- **READMEs rewritten** for what the addon is now: Retail support (the TrinityCore pack and the
  Encounter Journal bosses), the settings window and loot-window effects, player gear, `/loot
  journal`, and the seven-folder layout.
- **Accuracy claims corrected.** The old "accurate and complete" wording for the Classic data now
  says plainly that it is TBC-era Wowhead data, which suits TBC Classic and can be inaccurate on
  WoW: Forever.
- Developer notes now cover regenerating the Retail pack and running the offline test.

## [1.3.0] - 2026-10-20

- **Loot window polish.** Each row gets a drop-rate bar behind it (width = the chance), a
  quality-coloured border around its icon, and a sparkle beside rare-or-better drops under 2%.
  Rows fade in when a list opens. Optionally, a 3D model of the target sits in a portrait card
  beside the window (off by default).
- **A new settings window**, in the style of FlareUI by Malkkav (MIT): bronze trim, a page
  list on the left, foldable sections in the middle, and a panel on the right that explains
  whatever you hover. Pages: General, Appearance and Keybinds. `/wid` toggles it, `/wid appearance`
  opens that page, and the gear in either window opens it too. The game's own AddOns settings
  keep a small entry with an "Open settings" button.
- **Appearance:** theme swatches (Blizzard, ElvUI, and the new Slate and Parchment), accent
  colour, window opacity and scale, row height (compact, normal, roomy), a switch for each loot
  list effect, and a two-click "Reset appearance". Changes apply to open windows straight away;
  only switching to or from ElvUI needs a `/reload`.
- **Docs:** the READMEs now say plainly that the bundled loot data is TBC-era, so it can be
  inaccurate on WoW: Forever, whose content is Vanilla.

## [1.2.1] - 2026-10-18

- **`/wid`** opens the settings panel directly (same as `/loot config`).
- **Fixed: a player's gear list was incomplete the first time it opened.** Gear was read
  before the inspect reply arrived and never again once the worn items' data loaded, so only
  a second press showed everything. Slots are now kept by item id while their data loads, and
  the list is re-read when inspect data arrives, when item data arrives, and on a short
  timer after the request.
- **One collapsible entry in the AddOns list.** All parts (the main addon, the five Classic
  data packs and the Retail pack) now share `## Group: WhatItDrops`, so they fold under a single
  "WhatItDrops" header the way multi-part addons like Spoken do.
- **Addon icon**: the treasure-chest logo, shipped as `icon.tga` and used for every part.

## [1.2.0] - 2026-10-09

Retail (Midnight 12.1) support.

- **Retail creature loot** from the TrinityCore TDB world database: a new
  `WhatItDrops_Retail` LoadOnDemand pack (8,399 creatures, real drop chances). Item names
  and quality come from the client at runtime.
- **Current dungeon and raid bosses** are read from the Encounter Journal, matched to your
  target by name (the instance you are standing in wins). The Journal has no drop rates, so
  rows show the item slot instead. The Journal's own class/spec filter and difficulty are
  borrowed for the lookup and put back afterwards.
- `/loot bosses` lists the Journal's encounters for the current instance; the browser
  searches Journal bosses alongside creatures.
- `/loot journal [boss]` reports whether the Journal source is available and what it indexed,
  for when a boss goes missing.
- All TOCs now list interface `120100` alongside `16001` and `20505`.

## [1.1.0] - 2026-10-09

WoW Forever support.

- **Runs on WoW Forever** (interface `16001`) alongside the TBC Classic / Anniversary
  client, from one set of files. Forever serves Classic content from the Midnight 12.x
  client, so it reports a Classic project id while exposing only the modern API.
- Item lookups moved to `C_Item.GetItemInfo` / `C_Item.GetItemIconByID`; the loose
  `GetItemInfo` / `GetItemIcon` globals no longer exist on Midnight. Icon lookups are
  now nil-guarded, because `C_Item.GetItemIconByID` raises on a nil id where the old
  global returned nothing (quest objectives that never resolved to an item hit this).
- **Quest required-items view** reads the modern quest log when that's what the client
  has: quests are addressed by questID via `C_QuestLog.GetSelectedQuest`, and objectives
  come from `C_QuestLog.GetNumQuestObjectives` + `GetQuestObjectiveInfo`, using the
  reported fulfilled/required counts instead of re-parsing the localised text. The
  classic leader-board path is kept and still wins on clients that have it.
- The **Loot Needed** button attaches to `QuestMapFrame` when there's no standalone
  `QuestLogFrame`, and is skipped quietly if neither exists (`/loot quest` still works).
- Wowhead links resolve to the **classic** database on Forever.
- **Settings survive login on WoW Forever.** Forever hands over SavedVariables after
  `ADDON_LOADED`, so defaults seeded there could be discarded moments later. Defaults are
  now seeded again at `PLAYER_LOGIN`.
- Quality colouring, shift-click chat links and ctrl-click dressing-room previews no longer
  depend on a single legacy global each; a missing one degrades to a plain row / no-op
  instead of raising.

## [1.0.1] - 2026-06-07

Bug-fix release.

- **Fixed a client freeze/crash** when selecting "Don Carlos (1)" in the browser. That
  NPC carried a corrupted loot table (~8,700 items, all at 100%) that tried to render
  thousands of rows in a single frame. Removed the bad entry, added a hard cap on
  rendered rows, and added a guard in the data generator so an oversized reference dump
  can never be shipped again.
- The loot/item window now always sits **above** the browser, instead of being hidden
  behind the browser it was launched from.
- **Flat / ElvUI skin:** fixed leftover empty boxes (the hidden Back button and URL box
  left orphaned backdrops floating in the window) and skinned the previously-unstyled
  scrollbar.

## [1.0] - 2026-06-07

Initial release as **WhatItDrops**. This is the addon previously published as
**LootLink** (versions 1.0–1.4), rebranded under a new name — same features, same data.

- Targetable loot tables with Wowhead-accurate drop rates (via the **LootCodex** GPLv3
  database, derived from `cmangos/tbc-db`).
- Item & NPC browser, "who drops this" lookups, and instance boss lists.
- Quest-loot view ("Loot Needed" in the quest log) and a yellow **!** marker on
  quest-class drops.
- Per-region **LoadOnDemand** data packs, so memory tracks where you actually play.
- Minimap button, Blizzard / ElvUI theming, settings panel, and keybinds.

Commands: `/loot` (target lookup), `/loot config`, `/loot browse`, `/fullloot`, and
`/whatitdrops`.

[1.9.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.8.0...v1.9.0
[1.8.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.7.1...v1.8.0
[1.7.1]: https://github.com/SokratisV/WhatItDrops/compare/v1.7.0...v1.7.1
[1.7.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.6.1...v1.7.0
[1.6.1]: https://github.com/SokratisV/WhatItDrops/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.5.5...v1.6.0
[1.5.5]: https://github.com/SokratisV/WhatItDrops/compare/v1.5.4...v1.5.5
[1.5.4]: https://github.com/SokratisV/WhatItDrops/compare/v1.5.3...v1.5.4
[1.5.3]: https://github.com/SokratisV/WhatItDrops/compare/v1.5.2...v1.5.3
[1.5.2]: https://github.com/SokratisV/WhatItDrops/compare/v1.5.1...v1.5.2
[1.5.1]: https://github.com/SokratisV/WhatItDrops/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.3.1...v1.4.0
[1.3.1]: https://github.com/SokratisV/WhatItDrops/compare/v1.3.0...v1.3.1
[1.3.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/SokratisV/WhatItDrops/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/SokratisV/WhatItDrops/compare/v1.0.1...v1.1.0
[1.0.1]: https://github.com/SokratisV/WhatItDrops/compare/v1.0...v1.0.1
[1.0]: https://github.com/SokratisV/WhatItDrops/commits/master
