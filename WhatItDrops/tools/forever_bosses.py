"""Dungeon and raid boss loot of WoW: Forever that the other sources do not cover yet (DEV ONLY).

LibForeverLoot  github.com/Danpiel/LibForeverLoot  dataset/forever-loot.json  (MIT; its counts are EG
Link's, CC BY 4.0, and the guild Chain Reaction's own, MIT) lists the bosses of every Forever dungeon
and raid, with what players saw them drop and over how many loot windows ("seen").

It only fills gaps, after forever_overlay.py has run:
  * a drop we already list keeps its chance;
  * a drop players saw is added with the chance of the larger sample, Drop Tables' corpses or
    LibForeverLoot's loot windows. It is marked "early" with that sample's size, because it has fewer
    corpses behind it than forever_overlay.MIN_CORPSES;
  * below MIN_EARLY corpses, for quest items, and where the larger sample never had the item, the
    chance is written as 0, which the addon shows as "?";
  * drops LibForeverLoot lists but nobody saw (chance 0) come partly from AtlasLoot and fan sites, so
    they are used only when ForeverDB or Drop Tables lists the same drop on its own. On creatures the
    CMaNGOS data already describes only Forever's own items (FOREVER_IDS) are taken from these;
  * encounters whose loot is in a chest the container data already covers are left out;
  * what several creatures of one encounter drop goes to those ForeverDB or Drop Tables name for it,
    else to those of them without loot of their own.
"""
import collections
import json

MIN_EARLY = 3            # corpses or loot windows before a chance is worth showing at all
MIN_DROPS = 2            # a Drop Tables item LibForeverLoot does not list has to have dropped this often
FOREVER_IDS = 200000     # item ids from here on exist only on Forever


class Bosses:
    def __init__(self, path, overlay):
        data = json.load(open(path, encoding="utf-8"))
        self.instances = data["instances"]
        self.names = {int(k): v.get("name") for k, v in (data.get("creatures") or {}).items()}
        for inst in self.instances:              # else the encounter's name ("Ravus and Darlissa")
            for b in inst["bosses"]:
                for c in b.get("creatures") or []:
                    self.names[c] = self.names.get(c) or b.get("name")
        self.build = data.get("build")
        self.overlay = overlay

    def _encounters(self, chests):
        """-> (map, creatures, windows, {item: percent seen}, {items nobody saw})"""
        for inst in self.instances:
            for b in inst["bosses"]:
                cs = b.get("creatures") or []
                if not cs or b.get("kind") not in ("boss", "rare"):
                    continue
                if any(o in chests for o in b.get("objects") or []):
                    continue
                loot = b.get("loot") or []
                yield (inst["map"], cs, b.get("seen") or 0,
                       {r[0]: float(r[1]) for r in loot if r[1] > 0}, {r[0] for r in loot if not r[1] > 0})

    def apply(self, npc_rows, items, measured, quest_class, world_items, chests=()):
        """Rewrites npc_rows in place. Returns (early, names, maps, stats):
        early {npc: (corpses, {items whose chance is early})}; corpses is 0 for a creature without any
        known chance; names {npc: name} of the creatures added; maps {map: {npc, ...}} of the bosses."""
        ov = self.overlay
        listed = ov.npc_drops
        stats = collections.Counter()
        maps = collections.defaultdict(set)
        found = {}                       # npc -> [windows, {item: pct}, {unseen items}]
        for m, cs, windows, seen, unseen in self._encounters(set(chests)):
            for c in cs:
                maps[m].add(c)
                found.setdefault(c, [0, {}, set()])
            for it in list(seen) + sorted(unseen):
                owners = [c for c in cs if it in listed.get(c, ()) or it in ov.dropped(c)]
                if it in unseen and not owners:
                    stats["unconfirmed"] += 1
                    continue
                for c in owners or [c for c in cs if c not in npc_rows] or cs:
                    if it in seen:
                        found[c][1][it] = max(seen[it], found[c][1].get(it, 0))
                    else:
                        found[c][2].add(it)
            for c in cs:
                found[c][0] = max(found[c][0], windows)

        early, names = {}, {}
        for npc, (windows, seen, unseen) in sorted(found.items()):
            had = npc in npc_rows
            spec, world = npc_rows.get(npc, ({}, {}))
            spec = dict(spec)            # creatures sharing a loot table share these rows
            counts = ov.counts(npc)
            n, rates = windows, seen
            if counts and counts[2] >= windows:
                share = min(1.0, counts[1] / counts[0])
                n, rates = counts[2], {i: 100.0 * share * d / counts[2] for i, d in counts[3].items() if d > 0}
            want = set(seen) | {i for i in unseen if not had or i >= FOREVER_IDS}
            if not had and counts:
                want |= {i for i, d in counts[3].items()
                         if d >= MIN_DROPS and i not in world_items and i in rates}
            marked = set()
            for it in sorted(want):
                if it in spec or it in world or it in ov.nyi_items or (had and it in world_items):
                    continue
                if npc in measured and it in ov.dropped(npc) and not quest_class(it):
                    continue             # measured, and too rare for forever_overlay to list
                if it not in items:
                    meta = ov.item_meta(it)
                    if not meta:
                        continue
                    items[it] = meta
                if npc not in measured and n >= MIN_EARLY and rates.get(it, 0) > 0 and not quest_class(it):
                    spec[it] = min(100.0, rates[it])
                    marked.add(it)
                    stats["early"] += 1
                else:
                    spec[it] = 0
                    stats["unknown"] += 1
            if not spec and not world:
                continue
            if not had:
                name = ov.npc_name(npc) or self.names.get(npc)
                if not name:
                    stats["unnamed"] += 1
                    continue
                names[npc] = name
                stats["new_npcs"] += 1
            npc_rows[npc] = (spec, world)
            if marked:
                early[npc] = (n, marked)
            elif not had:
                early[npc] = (0, set())
        maps = {m: {c for c in cs if c in npc_rows} for m, cs in maps.items()}
        return early, names, {m: cs for m, cs in maps.items() if cs}, stats

    def licence_text(self):
        return "\n".join([
            "3. LibForeverLoot (https://github.com/Danpiel/LibForeverLoot%s), MIT licence, copyright (c) 2026" % (
                ", build %s" % self.build if self.build else ""),
            "   Danpiel: the bosses of WoW: Forever's dungeons and raids and what players saw them drop.",
            "   Its counts come from these sources:",
            "   - Data from Efficient Games (https://efficient.games), licensed under CC BY 4.0",
            "     (https://creativecommons.org/licenses/by/4.0/): EG Link output for WoW Forever",
            "     (https://github.com/JIVESCORP/eg-link-output-wowf).",
            "   - The players of the guild Chain Reaction (https://cr.danpiel.net), MIT licence.",
            "   Changed by WhatItDrops: used only for drops the sources above give no chance for, and merged with",
            "   the Drop Tables counts as described in tools/forever_bosses.py. Drops LibForeverLoot lists without",
            "   a chance are used only where ForeverDB or Drop Tables lists them too.",
            "",
            "   MIT License (LibForeverLoot, Copyright (c) 2026 Danpiel; and AllTheThings, Copyright (c) 2026",
            "   AllTheThings WoW Addon, https://github.com/ATTWoWAddon/AllTheThings, whose boss loot lists reach",
            "   this data through ForeverDB and LibForeverLoot)",
            "",
            "   Permission is hereby granted, free of charge, to any person obtaining a copy of this software and",
            "   associated documentation files (the \"Software\"), to deal in the Software without restriction,",
            "   including without limitation the rights to use, copy, modify, merge, publish, distribute,",
            "   sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is",
            "   furnished to do so, subject to the following conditions:",
            "",
            "   The above copyright notice and this permission notice shall be included in all copies or",
            "   substantial portions of the Software.",
            "",
            "   THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT",
            "   NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND",
            "   NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,",
            "   DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT",
            "   OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.",
            "",
        ])
