"""WoW: Forever overlay for the vanilla data (DEV ONLY).

The CMaNGOS classic-db describes Vanilla 1.12. WoW: Forever changed loot, added creatures and items,
and added quests, so two Forever sources are laid over the CMaNGOS numbers:

  Drop Tables  github.com/valcheffnet/DropTables  data/shared.json
               Kill and loot counts recorded by players on WoW: Forever (it also imports the Everloot
               and EG Link counts). Data under CC BY-SA 4.0: "Forever Drop Tables contributors,
               https://github.com/valcheffnet/DropTables".
  ForeverDB    github.com/foreverfraddons/forever-db  releases/latest forever.json.gz
               Merged WoW: Forever database (GPL v3): names of Forever-only items and creatures,
               Forever's quest objectives, and the items Forever never implemented.

Rules (a measured rate needs MIN_CORPSES opened corpses of that creature behind it):
  * a drop the players measured replaces the CMaNGOS chance, which keeps its own value otherwise;
  * a CMaNGOS drop that should have shown up by now and never did is dropped
    (chance of seeing none of it in that many corpses below 0.1%);
  * a measured drop CMaNGOS does not list is added, unless the item is one of the shared world-drop
    pools' items (those belong to the world section, and a handful of kills says nothing about them);
  * quest items keep the CMaNGOS chance: players without the quest never see them, so the counts
    are not the chance a quest holder gets;
  * creatures only Forever has are added with what was measured on them;
  * items ForeverDB lists as never implemented on Forever are removed everywhere.
  chance = lootable/kills * drops/opened, as Drop Tables itself computes it (all group sizes added up).
"""
import json

MIN_CORPSES = 20         # opened corpses before a creature's measured rates are trusted
MIN_SKINNED = 10         # skinned corpses before the measured skinning replaces the CMaNGOS table
GONE_P = 0.001           # a CMaNGOS drop never seen in that many corpses, at this likelihood or less, is gone
MIN_PCT = 0.5            # measured drops below this are left out (one lucky drop in many corpses)

ALLIANCE = 1 | 4 | 8 | 64 | 1024     # Human, Dwarf, Night Elf, Gnome, Draenei
HORDE = 2 | 16 | 32 | 128 | 512      # Orc, Undead, Tauren, Troll, Blood Elf


def race_side(mask):
    """A race mask -> "A" / "H" when only one faction's races are in it, else None (0 and -1 mean all)."""
    if not mask or mask < 0:
        return None
    a, h = mask & ALLIANCE, mask & HORDE
    if a and not h:
        return "A"
    if h and not a:
        return "H"
    return None


class Overlay:
    def __init__(self, droptables_path, foreverdb_path):
        dt = json.load(open(droptables_path, encoding="utf-8"))
        self.dt_attribution = dt.get("attribution")
        self.dt_imports = dt.get("imports") or []
        self.mobs = {int(k): v for k, v in dt["mobs"].items()}
        fdb = json.load(open(foreverdb_path, encoding="utf-8"))
        self.fitem = {int(k): v for k, v in fdb["item"].items()}
        self.fnpc = {int(k): v for k, v in fdb["npc"].items()}
        self.nyi_items = {int(k[1:]) for k in fdb.get("nyi", {}) if k.startswith("i")}
        self.nyi_quests = {int(k[1:]) for k in fdb.get("nyi", {}) if k.startswith("q")}
        self.qx = fdb.get("qx", {})
        # creature -> the items ForeverDB says it drops (its rows are {npc, chance per 10000}, chance 0 = unknown)
        self.npc_drops = {}
        for it, rows in (fdb.get("drop") or {}).items():
            for r in rows:
                if isinstance(r, list) and r:
                    self.npc_drops.setdefault(r[0], set()).add(int(it))
        self.build = (fdb.get("meta") or {}).get("build")
        # object names in each client language (a chest is found by the name its tooltip shows)
        self.obj_loc = {loc: {int(e): n for e, n in v["obj"].items() if n}
                        for loc, v in (fdb.get("loc") or {}).items() if isinstance(v, dict) and v.get("obj")}

    # ---- counts of one creature, all group sizes added up
    def counts(self, npc):
        m = self.mobs.get(npc)
        if not m:
            return None
        kills = lootable = opened = 0
        items = {}
        for b in (m.get("buckets") or {}).values():
            kills += b.get("kills", 0)
            lootable += b.get("lootable", 0)
            opened += b.get("opened", 0)
            for it, c in (b.get("items") or {}).items():
                items[int(it)] = items.get(int(it), 0) + c.get("drops", 0)
        if kills <= 0 or opened <= 0:
            return None
        return kills, lootable, opened, items

    def dropped(self, npc):
        """-> {item, ...} players recorded from that creature, however few corpses are behind it."""
        c = self.counts(npc)
        return {i for i, d in c[3].items() if d > 0} if c else set()

    def measured(self, npc):
        """-> (opened corpses, {item: percent}) when enough corpses back it, else None."""
        c = self.counts(npc)
        if not c or c[2] < MIN_CORPSES:
            return None
        kills, lootable, opened, items = c
        share = min(1.0, lootable / kills)
        rates = {it: 100.0 * share * d / opened for it, d in items.items() if d > 0}
        return opened, share, rates

    def skinning(self, npc):
        """-> {item: percent} measured on Forever when enough corpses were skinned, else None."""
        m = self.mobs.get(npc) or {}
        s = m.get("skins")
        if not s or s.get("skinned", 0) < MIN_SKINNED:
            return None
        n = s["skinned"]
        out = {int(it): 100.0 * c.get("drops", 0) / n for it, c in (s.get("items") or {}).items()}
        return {i: p for i, p in out.items() if p >= MIN_PCT}

    def item_meta(self, item):
        """-> {name, Quality, class} from ForeverDB, or None."""
        r = self.fitem.get(item)
        if not r or not r[0]:
            return None
        return {"entry": item, "name": r[0], "Quality": r[1] or 0, "class": r[4] if len(r) > 4 and r[4] is not None else 0}

    def npc_name(self, npc):
        r = self.fnpc.get(npc)
        if r and r[0]:
            return r[0]
        return (self.mobs.get(npc) or {}).get("name")

    def quest_items(self):
        """-> {item: {quest, ...}}: the item objectives of Forever's quests (QuestieDB via ForeverDB)."""
        out = {}
        for q, row in self.qx.items():
            q = int(q)
            if q in self.nyi_quests or not isinstance(row, list) or len(row) < 10:
                continue
            objs = row[9] or []
            for o in objs:
                it = o[0] if isinstance(o, list) else o
                if isinstance(it, int) and it > 0:
                    out.setdefault(it, set()).add(q)
        return out

    def quest_side(self, quest):
        """-> "A" / "H" when Forever's quest is for one faction only, None when for both, or when
        ForeverDB does not know the quest. qx[q][0] holds the faction (1 Alliance, 2 Horde) above
        bit 32 and the race mask below it."""
        row = self.qx.get(str(quest))
        if not isinstance(row, list) or not row or not isinstance(row[0], int):
            return None
        faction = row[0] >> 32
        if faction == 1:
            return "A"
        if faction == 2:
            return "H"
        return race_side(row[0] & 0xFFFFFFFF)

    def knows_quest(self, quest):
        return str(quest) in self.qx

    def licence_text(self, more=""):
        """The credits and licence notices that must travel with the Forever data; `more` adds a source's."""
        out = [
            "WoW: Forever data in WhatItDrops: credits and licences",
            "=" * 56,
            "",
            "The WoW: Forever loot data (WhatItDrops_*/WhatItDrops_*_Vanilla.lua and WhatItDrops/Data/Forever/)",
            "is the CMaNGOS classic-db (https://github.com/cmangos/classic-db, GNU GPL v3) resolved into drop",
            "chances, with the following laid over it. WhatItDrops as a whole is distributed under the GNU GPL v3.",
            "",
            "1. Drop Tables (https://github.com/valcheffnet/DropTables): kill, loot and skinning counts recorded",
            "   by players on WoW: Forever. Data under CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/).",
            "   Credit: \"%s\"." % (self.dt_attribution or "Forever Drop Tables contributors, https://github.com/valcheffnet/DropTables"),
            "   Changed by WhatItDrops: the counts were turned into drop chances per kill (lootable/kills x",
            "   drops/opened) for creatures with at least %d opened corpses (skinning: %d skinned corpses), and" % (MIN_CORPSES, MIN_SKINNED),
            "   merged with the CMaNGOS chances as described in tools/forever_overlay.py.",
            "   CC BY-SA 4.0 material may be adapted under the GNU GPL v3 (Creative Commons' compatible-licence",
            "   list); the Drop Tables data itself stays under CC BY-SA 4.0.",
            "",
            "   The Drop Tables data includes counts imported from these sources, whose notices follow:",
        ]
        for imp in self.dt_imports:
            out += ["", "   - %s (%s), %s" % (imp.get("name"), imp.get("url"), imp.get("license"))]
            if imp.get("copyright"):
                out.append("     %s" % imp["copyright"])
            for line in (imp.get("notice") or "").splitlines():
                out.append("     " + line if line.strip() else "")
        out += [
            "",
            "2. ForeverDB (https://github.com/foreverfraddons/forever-db), GNU GPL v3: the names of items and",
            "   creatures only WoW: Forever has, the item objectives of Forever's quests and which faction",
            "   each quest is for, the names of objects in each client language, and the list of items and",
            "   quests Forever never implemented%s." % (" (build %s)" % self.build if self.build else ""),
            "",
        ]
        out += more.splitlines()
        out += [
            "World of Warcraft and related names are trademarks of Blizzard Entertainment. WhatItDrops is not",
            "affiliated with Blizzard Entertainment or with any of the projects above.",
        ]
        return "\n".join(out) + "\n"

    # ---- the loot overlay itself
    def apply(self, npc_rows, items, quest_class, world_items):
        """Rewrites npc_rows in place. Returns (measured {npc: corpses}, new_npc_names {npc: name}, stats)."""
        stats = {"replaced": 0, "added": 0, "gone": 0, "new_npcs": 0, "nyi": 0}
        measured = {}
        new_names = {}

        def known(it):
            if it in items:
                return True
            meta = self.item_meta(it)
            if meta:
                items[it] = meta
                return True
            return False

        for npc in sorted(set(npc_rows) | set(self.mobs)):
            m = self.measured(npc)
            if npc in npc_rows:
                spec, world = npc_rows[npc]
            elif m:
                spec, world = {}, {}
            else:
                continue
            if m:
                opened, share, rates = m
                for it in list(spec):
                    if quest_class(it):
                        continue
                    if it in rates:
                        spec[it] = rates[it]
                        stats["replaced"] += 1
                    else:
                        q = min(1.0, spec[it] / 100.0 / max(share, 0.01))   # chance per opened corpse
                        if (1.0 - q) ** opened < GONE_P:
                            del spec[it]
                            stats["gone"] += 1
                for it, p in rates.items():
                    if it in spec or it in world or it in world_items or p < MIN_PCT:
                        continue
                    if it in self.nyi_items or not known(it) or quest_class(it):
                        continue
                    spec[it] = p
                    stats["added"] += 1
                measured[npc] = opened
            for it in [i for i in spec if i in self.nyi_items]:
                del spec[it]
                stats["nyi"] += 1
            for it in [i for i in world if i in self.nyi_items]:
                del world[it]
                stats["nyi"] += 1
            if npc not in npc_rows:
                if not spec:
                    continue
                name = self.npc_name(npc)
                if not name:
                    continue
                new_names[npc] = name
                stats["new_npcs"] += 1
            npc_rows[npc] = (spec, world)
        return measured, new_names, stats
