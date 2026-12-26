# WhatItDrops

**Target any enemy in World of Warcraft (Retail, WoW: Forever or TBC Classic) and instantly see its loot table.**

[![License: GPL v3](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
[![Release](https://img.shields.io/github/v/release/SokratisV/WhatItDrops)](https://github.com/SokratisV/WhatItDrops/releases/latest)
![WoW](https://img.shields.io/badge/WoW-Retail%20%2F%20Forever%20%2F%20TBC%20Classic-f8b700)
![Interface](https://img.shields.io/badge/interface-120100%20%7C%2016001%20%7C%2020505-555)

> **WoW: Forever data.** Forever loads its own database, chosen by its own `_Forever.toc` files: the CMaNGOS **Vanilla 1.12** one, with drop rates **measured on WoW: Forever itself** laid over it wherever players have recorded enough kills (from [Drop Tables](https://github.com/valcheffnet/DropTables)), plus the creatures and items only Forever has. The loot window says when a creature's chances were measured on Forever and over how many kills; the rest are still Vanilla's numbers, so treat those as a guide. `/loot data` says which database your client loaded.

> **Client support.** One download runs on **Retail** (interface `120100`), **WoW Forever**
> (`16001`) and the **TBC Classic / Anniversary** client (`20505`). Forever serves Classic content
> from the Midnight 12.x client, so it reports a Classic project id but only exposes the modern
> namespaced API; every call that moved is feature-detected rather than switched on project id.

> **Languages.** The interface is translated into English, Deutsch, Español (España and México), Français, Italiano, Português (Brasil), Русский, 한국어, 简体中文 and 繁體中文; the game client's own language is used automatically. Item and creature names follow your client too, where the client can tell us them: on a non-English Classic client the browser's search and the quest view work in your language (the first search collects the item names in the background, a few at a time, and remembers them), and creature names are asked of the client one at a time as they are shown. Anything the client can't name stays in English, and searching in English always works. Check what your client gives with `/loot names`.

WhatItDrops shows you what whatever you are looking at drops, with no website and no alt-tab.
Target a mob, open the window, and see its loot and how often it drops. Search items or creatures
by name, drill into "who drops this", list the bosses of the instance you are standing in, and see
which items a quest needs and where they come from.

<!--
Screenshots: drop images into docs/ and reference them here, e.g.
![Loot window](docs/loot-window.png)
![Item browser](docs/browser.png)
-->

## Features

- 🎯 **Loot table for your target**, via `/loot`, a keybind, or auto-show on target.
- 🔎 **Item and creature browser.** Search by name; click an item to see every creature that
  drops it, or click a creature to open its loot table.
- 🐉 **Instance boss list.** With no target inside a dungeon or raid, the keybind lists that
  instance's bosses, each clickable to its loot. **WoW: Forever hides which creature you target
  inside instances**, so there the keybind (or `/loot`) lists every creature of the dungeon,
  bosses first: click the one you are fighting.
- 🔪 **Skinning.** At the top of a creature's loot, what skinning its corpse gives (or herbalism, mining
  or engineering, for the few creatures gathered that way). A box in the loot window turns it off.
- ✅ **Hide done quests.** An option (in the loot window and the settings) leaves out quest items
  once every quest that needs them is done.
- 🧰 **Chests, herbs and ore veins** (Classic clients). Hover one and its tooltip lists what it can
  give, likeliest first; press the loot keybind while hovering to see the whole list in the loot
  window. Where one name means different chests in different places (a Battered Chest in Elwynn is
  not one in the Barrens), the one spawned nearest you is shown.
- 🛡️ **Only your faction's drops.** Items only the other faction can use, such as the items its
  quests need, are left out of loot lists (on by default; switch it off in the settings).
- ⚔️ **Hide in combat.** An option closes the loot window and the browser while you fight and brings
  them back afterwards.
- 📜 **Quest loot.** A **"Loot Needed"** button in the quest log shows the items the selected
  quest needs and where they drop. It can be turned off in the settings, made round like a minimap button, or Shift-dragged elsewhere. Quest-class drops are flagged with a yellow **!**.
- 🎚️ **Chance filter.** Type a minimum and/or maximum chance right in the loot window to hide drops below or above it (for example only the rare ones).
- 🧍 **Player gear.** Target another player to see what they have equipped.
- 🗺️ **Retail bosses from the Encounter Journal.** Current dungeon and raid bosses are read from
  the game itself, so they stay current. The Journal has no drop rates, so those rows show the
  item slot instead.
- ✨ **Loot window polish.** A drop-rate bar behind each row, quality-coloured icon borders, a
  sparkle on rare-or-better drops under 2%, rows that fade in, and an optional 3D model of the
  target. Each effect has its own switch.
- 🎨 **Settings window.** Themes (**Flare**, the default, in the style of FlareUI; Blizzard, ElvUI, Slate, Parchment), accent colour, opacity,
  scale and row height, all applied live. Every setting is explained in a panel as you hover it.
- 🗺️ **Minimap button.** Left-click reloads the UI, right-click does a loot lookup, drag to
  reposition. Toggle it in the settings.
- 🪶 **Lightweight.** Per-region data loads **on demand**, so memory tracks where you actually
  play. On the Classic clients, item and creature names are baked in (no `GetItemInfo`
  flicker); on Retail they come from the game.

## Usage

| Command | What it does |
|---|---|
| `/loot` (or `/fullloot`) | Loot table for your current target. |
| `/loot browse [text]` | Search items **or** creatures by name. |
| `/loot bosses` | The bosses of the instance you are in. |
| `/loot quest` | Items the selected quest needs, and where they drop. |
| `/loot data` | Which loot database this client loaded (Vanilla for WoW: Forever, TBC for the TBC clients). |
| `/loot keywatch` / `/loot keycheck` | Name the addon frame that blocks the keyboard in combat (watch every fight, or check now). |
| `/loot names` | Non-English clients: how many item and creature names your client has given us, and whether it names the creature you are targeting. |
| `/loot auto` | Toggle auto-show on target. |
| `/wid` (or `/loot config`) | Open the settings window. |
| `/wid appearance` | Open it on the Appearance page. |
| `/wid export` / `/wid import` | Copy your whole setup as one line of text, or paste one back. |
| `/loot journal [boss]` | Retail: say whether the Encounter Journal source is working and what it found. Useful when a boss is missing. |

**Keybind** (default **CTRL-L**, set once and only if that key is free): looks up your target,
or the chest, herb or vein under your mouse.
With no target inside a dungeon or raid it lists that instance's bosses; otherwise it opens the
item browser. Rebind it on the Keybinds page. Pressing it again closes the window it opened (unless your target
changed); that can be switched off on the same page.

In the loot window: **Hide common loot** drops greys and whites, **Show world drops** includes
the generic world-drop pool (Classic data only), with the mouse over the window **Ctrl+C** reveals the Wowhead link (press again
to copy and close), **Ctrl-click** previews an item in the dressing room, and **Shift-click**
links it in chat.

## What's in this repo

A small **family of addons**: one always-loaded UI addon plus data packs that load on demand.

| Addon | Loads | Purpose |
|---|---|---|
| **WhatItDrops** | always (about 1 MB) | The windows, slash commands, keybinds, settings, item browser, the data loader, and (on Classic clients) baked item and creature names. |
| **WhatItDrops_EasternKingdoms** / **_Kalimdor** / **_Outland** / **_Instances** / **_Misc** | on demand (about 0.3 to 1.5 MB each) | Classic-side loot data per continent or instance, loaded only for the region you are in. |
| **WhatItDrops_Retail** | on demand (about 3 MB) | Retail creature loot, loaded only on Retail. |

> ⚠️ All the folders must sit **directly** under `Interface/AddOns/`. The data packs are separate
> `LoadOnDemand` addons that the main addon loads by name, so they can't be nested inside one
> folder. The download contains all of them; the ones your client doesn't use simply stay unloaded.

## Data and accuracy

- **Classic clients.** Everything comes from the **CMaNGOS** world databases (GPL v3): loot tables
  resolved into plain drop chances, item names and quality, creature names, bosses and quest-item
  flags, skinning tables, chest, herb and vein loot with where each one spawns, which quests need
  each quest item, and which items are for one faction only (their races, or their quests'). **TBC Classic** uses
  `cmangos/tbc-db` (TBC 2.4.3); **WoW: Forever** uses `cmangos/classic-db` (Vanilla 1.12), loaded
  through its own `_Forever.toc` files so each client parses only its own database. Both are taken
  from the projects' current release builds. Creatures are bucketed into per-continent and
  per-instance packs using the spawn tables.
- **WoW: Forever on top.** Kill, loot and skinning counts players recorded on Forever
  ([Drop Tables](https://github.com/valcheffnet/DropTables), which also gathers the Everloot and EG Link
  counts) replace the Vanilla chances for every creature with at least 20 looted corpses: drops seen
  there get the measured chance, drops that should have shown up and never did are removed, and
  drops Vanilla never had are added. Quest items keep the database chance (players without the quest
  never see them). [ForeverDB](https://github.com/foreverfraddons/forever-db) names the creatures and
  items only Forever has, adds Forever's quests and which faction each one is for, gives the names of
  chests, herbs and veins in every client language, and lists what Forever never implemented.
- **WoW: Forever's bosses.** Dungeon and raid bosses with too few recorded kills for that are filled in from
  [LibForeverLoot](https://github.com/Danpiel/LibForeverLoot) and the smaller Drop Tables counts. Those chances
  are marked `~`, with the number of kills behind them; `?` means the item drops but nobody knows how often.
- **Retail creatures.** Loot and chances come from the **TrinityCore** `TDB` world database
  (GPL v3), covering about 8,400 creatures. It has no loot for current instanced bosses, because
  Retail builds that from the Encounter Journal.
- **Retail bosses.** Read live from the in-game Encounter Journal: always current, but items only,
  with no drop rates.

> **Boss list note (Classic clients):** there is no Encounter Journal API there, so bosses are
> derived from the world database (a single-spawn rare-or-better dropper, or a Rank 3 elite). That
> covers 5-man rosters well; the gap is script-**summoned** raid bosses (Ragnaros, Majordomo,
> Nefarian), which have no spawn point to map to an instance.

Regenerating the bundled data is documented in [`WhatItDrops/README.md`](WhatItDrops/README.md).

## Contributing

Bug reports and feature ideas are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and open an
[issue](https://github.com/SokratisV/WhatItDrops/issues). Changes are tracked in
[CHANGELOG.md](CHANGELOG.md).

## License and credits

Distributed under the **GNU General Public License v3.0**; see [LICENSE](LICENSE).

This project incorporates data generated from **cmangos/tbc-db** and **cmangos/classic-db**
(GPL v3), the **TrinityCore** TDB (GPL v3) and **ForeverDB** (GPL v3); as a derivative work it is
necessarily GPL v3. Credit to the **CMaNGOS**, **TrinityCore** and **ForeverDB** projects.
The WoW: Forever drop counts are from **Forever Drop Tables contributors,
https://github.com/valcheffnet/DropTables**, under CC BY-SA 4.0 (which may be adapted under the
GPL v3), and include counts from Blackthornes Farmer (MIT), Efficient Games' EG Link (CC BY 4.0)
and Everloot (CC BY-SA 4.0). Forever's boss lists are from **LibForeverLoot** by Danpiel (MIT), with data
from Efficient Games (CC BY 4.0) and AllTheThings (MIT). The full credits and notices ship in
`WhatItDrops/Data/Forever/LICENSE-DATA.txt`.
The settings window is in the style of **FlareUI** by Malkkav (MIT).
