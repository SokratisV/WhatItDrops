"""WhatItDrops Classic data generator (DEV ONLY).

Source: a CMaNGOS world database (GPL-3.0). Two flavours, each taken from the repository's
"latest" release (a complete world database rebuilt with every update applied; the Full_DB file
in the repository itself is only refreshed every year or two and lacks years of fixes):
  TBC       cmangos/tbc-db      releases/latest tbc-world-db.zip     (tbcmangos.sql)     -> tools/cmangos/tbcdb.sql
  vanilla   cmangos/classic-db  releases/latest classic-world-db.zip (classicmangos.sql) -> tools/cmangos/classic/classicdb.sql  (--vanilla)
  e.g.  gh release download latest -R cmangos/classic-db -p classic-world-db.zip
The vanilla flavour is what the WoW Forever client loads (its own *_Forever.toc files list it).

Everything the Classic clients ship is derived from that one dump:
  * loot percentages: the server's loot templates resolved into plain chances (cmangos_loot.py)
  * item names and quality, creature names
  * which creatures live where, so the data can be split into per-region packs
  * the dungeon boss list and the quest-item flags

Writes, under <AddOns dir> (TOCs are never touched):
  WhatItDrops_<Pack>/WhatItDrops_<Pack>.lua          the five regional packs   (vanilla: ..._<Pack>_Vanilla.lua)
  WhatItDrops/Data/WhatItDrops{Items,Bosses,QuestItems,Skinning}.lua   (vanilla: Data/Forever/...)
    Bosses also lists every looting creature of each instance (the loot window offers that list in
    dungeons, where the client hides which creature is targeted); QuestItems says which quests
    need each quest item (to hide a drop once its quests are done) and which items are for one
    faction only; Skinning is what skinning, herbalism, mining or engineering a corpse gives.
  WhatItDrops/Data/WhatItDropsObjects.lua   what chests, herbs and veins give (cmangos_objects.py)

WoW: Forever (--vanilla) can be laid over with what was measured on Forever itself, see
forever_overlay.py:  --droptables <Drop Tables data/shared.json>  --foreverdb <ForeverDB forever.json>
and its dungeon and raid bosses filled in where those know too little, see
forever_bosses.py:  --bosses <LibForeverLoot dataset/forever-loot.json>

Run:  python generate-from-cmangos.py <dump.sql> <AddOns dir> [--vanilla [--droptables F --foreverdb F [--bosses F]]]
"""
import collections
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cmangos_loot  # noqa: E402
import cmangos_objects  # noqa: E402
import forever_bosses  # noqa: E402
import forever_overlay  # noqa: E402
import tdbparse as t  # noqa: E402

PACKS = ["EasternKingdoms", "Kalimdor", "Outland", "Instances", "Misc"]
CONTINENTS = {0: "EasternKingdoms", 1: "Kalimdor", 530: "Outland"}
MAX_SPECIFIC = 500       # past this a table is a corrupted reference dump, not loot (cf. the Don Carlos bug)
WORLD_MIN_PCT = 0.1      # world-drop pools list hundreds of items at fractions of a percent; keep the real ones
WORLD_MAX_ROWS = 80
QUEST_CLASS = 12
# shown by /loot data, so it is easy to see which database a client loaded
SOURCE = {False: "CMaNGOS tbc-db (TBC 2.4.3)", True: "CMaNGOS classic-db (Vanilla 1.12)"}
SOURCE_OVERLAY = "CMaNGOS classic-db (Vanilla 1.12) + Forever drop counts (Drop Tables) + ForeverDB"
# creature_template.CreatureTypeFlags: what gathering its corpse takes (skinning when none of these)
GATHER_FLAGS = ((0x100, "h"), (0x200, "m"), (0x8000, "e"))     # herbalism, mining, engineering


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").strip() + '"'


def fmt(p):
    return "%g" % round(p, 2)


def pack_of(map_id):
    return CONTINENTS.get(map_id, "Instances")


def main(sql, addons, vanilla=False, droptables=None, foreverdb=None, bosses=None):
    print("Parsing spawns ...")
    guid_map = {}
    spawn_maps = collections.defaultdict(collections.Counter)       # entry -> {map: count}
    for r in t.rows(sql, "creature", ["guid", "id", "map"]):
        if r["id"]:
            spawn_maps[r["id"]][r["map"]] += 1
        else:
            guid_map[r["guid"]] = r["map"]
    # newer dumps leave creature.id at 0 for spawns whose creatures are listed in creature_spawn_entry
    for r in t.rows(sql, "creature_spawn_entry", ["guid", "entry"]):
        if r["guid"] in guid_map:
            spawn_maps[r["entry"]][guid_map[r["guid"]]] += 1

    print("Parsing templates ...")
    # the vanilla database has no heroic versions, so it has no HeroicEntry column
    want = ["Entry", "Name", "LootId", "Rank", "SkinningLootId", "CreatureTypeFlags"] + (["HeroicEntry"] if "HeroicEntry" in t.columns(sql, "creature_template") else [])
    tmpl = {r["Entry"]: r for r in t.rows(sql, "creature_template", want)}
    heroic_of = {r["HeroicEntry"]: e for e, r in tmpl.items() if r.get("HeroicEntry")}
    items = {r["entry"]: r for r in t.rows(sql, "item_template", ["entry", "name", "Quality", "class", "AllowableRace", "bonding", "startquest"])}

    print("Resolving loot ...")
    loot = cmangos_loot.Loot(sql)
    per_loot = {}
    npc_rows = {}
    skipped = []
    for entry, r in sorted(tmpl.items()):
        lid = r["LootId"]
        if not lid:
            continue
        if lid not in per_loot:
            spec, world = loot.for_loot_id(lid)
            spec = {i: p for i, p in spec.items() if i in items and round(p, 2) > 0}
            world = {i: p for i, p in world.items() if i in items and p >= WORLD_MIN_PCT}
            world = dict(sorted(world.items(), key=lambda kv: -kv[1])[:WORLD_MAX_ROWS])
            per_loot[lid] = (spec, world)
        spec, world = per_loot[lid]
        if not spec and not world:
            continue
        if len(spec) > MAX_SPECIFIC:
            skipped.append((entry, r["Name"], len(spec)))
            continue
        npc_rows[entry] = (spec, world)
    for entry, name, n in skipped:
        print("WARNING: skipping npc %d (%s): %d mob-specific drops looks like a corrupted reference dump" % (entry, name, n))

    overlay = None
    measured = {}
    boss_data, early, boss_maps, world_items = None, {}, {}, set()
    if vanilla and droptables and foreverdb:
        print("Laying the Forever counts over ...")
        overlay = forever_overlay.Overlay(droptables, foreverdb)
        for _, world in per_loot.values():
            world_items.update(world)
        measured, new_names, stats = overlay.apply(
            npc_rows, items, lambda i: items.get(i, {}).get("class") == QUEST_CLASS, world_items)
        for npc, name in new_names.items():
            tmpl[npc] = {"Entry": npc, "Name": name, "LootId": 0, "Rank": 0, "SkinningLootId": 0, "CreatureTypeFlags": 0}
        print("  %d chances replaced by Forever's, %d drops added, %d never seen on Forever dropped, %d creatures only Forever has, %d never-implemented rows removed; %d creatures measured"
              % (stats["replaced"], stats["added"], stats["gone"], stats["new_npcs"], stats["nyi"], len(measured)))

    # read here because a boss whose loot is in one of these chests needs no loot of its own
    obj_tmpl, obj_spawns = cmangos_objects.read(sql)
    if overlay and bosses:
        print("Filling in the bosses ...")
        boss_data = forever_bosses.Bosses(bosses, overlay)
        early, new_names, boss_maps, stats = boss_data.apply(
            npc_rows, items, measured, lambda i: items.get(i, {}).get("class") == QUEST_CLASS, world_items, set(obj_tmpl))
        for npc, name in new_names.items():
            tmpl[npc] = {"Entry": npc, "Name": name, "LootId": 0, "Rank": 0, "SkinningLootId": 0, "CreatureTypeFlags": 0}
        for m, ids in boss_maps.items():
            for npc in ids:
                if npc not in spawn_maps:            # Forever's own: CMaNGOS does not know where they are
                    spawn_maps[npc][m] = 1
        print("  %d creatures added, %d early chances, %d drops of unknown chance; %d unseen drops no other source lists left out, %d creatures without a name"
              % (stats["new_npcs"], stats["early"], stats["unknown"], stats["unconfirmed"], stats["unnamed"]))

    print("Resolving gathering ...")
    gather = {}                   # npc -> {item: pct}
    gather_kind = {}              # npc -> "h" / "m" / "e" (skinning when absent)
    for entry, r in tmpl.items():
        lid = r.get("SkinningLootId")
        g = None
        if lid:
            g = {i: p for i, p in loot.gather(lid).items() if i in items and round(p, 2) > 0}
        if overlay:
            m = overlay.skinning(entry)
            if m:
                g = {i: p for i, p in m.items() if i in items or overlay.item_meta(i) and items.setdefault(i, overlay.item_meta(i))}
        if g:
            gather[entry] = g
            flags = r.get("CreatureTypeFlags") or 0
            for bit, kind in GATHER_FLAGS:
                if flags & bit:
                    gather_kind[entry] = kind
                    break

    print("Resolving containers ...")
    nyi = overlay.nyi_items if overlay else set()

    def obj_loot_of(lid):
        g = loot.gather(lid, "gameobject_loot_template")
        return {i: p for i, p in g.items() if i in items and i not in nyi and round(p, 2) > 0}
    obj_loot = cmangos_objects.resolve(obj_tmpl, obj_loot_of)
    tables, obj_by_name = cmangos_objects.index(obj_tmpl, obj_loot, obj_spawns)
    obj_alias = cmangos_objects.localized(obj_tmpl, obj_loot, obj_spawns, overlay.obj_loc, tables) if overlay else {}
    obj_tables = tables.list

    print("Writing packs ...")
    suffix = "_Vanilla" if vanilla else ""
    buf = {p: [] for p in PACKS}
    item_ids = set()
    for entry in sorted(npc_rows):
        spec, world = npc_rows[entry]
        s = sorted(spec.items(), key=lambda kv: -kv[1])
        w = sorted(world.items(), key=lambda kv: -kv[1])
        flat = [str(len(s))]
        for i, p in s + w:
            flat.append("%d,%s" % (i, fmt(p)))
            item_ids.add(i)
        line = "d[%d]={%s}" % (entry, ",".join(flat))
        if entry in measured:
            line += "\nm[%d]=%d" % (entry, measured[entry])
        if entry in early:
            n, ids = early[entry]
            line += "\ne[%d]={%s}" % (entry, ",".join(map(str, [n] + sorted(ids))))
        maps = spawn_maps.get(entry) or spawn_maps.get(heroic_of.get(entry), None)
        parts = sorted({pack_of(m) for m in maps}) if maps else ["Misc"]
        for p in parts:
            buf[p].append(line)
    db_name = "classic-db" if vanilla else "tbc-db"
    for p in PACKS:
        d = os.path.join(addons, "WhatItDrops_" + p)
        os.makedirs(d, exist_ok=True)
        head = ("-- AUTO-GENERATED by tools/generate-from-cmangos.py -- do not edit.\n"
                "-- Partition: %s. Loot percentages resolved from the CMaNGOS %s (GPL v3).\n"
                "-- Flat: d[npc]={specificCount,item,pct,...}; the rows past specificCount are world drops.\n"
                "WhatItDropsFull = WhatItDropsFull or {}\nlocal d = WhatItDropsFull\n"
                "%s\n") % (p, db_name, ("-- m[npc]=N: the chances of that creature were measured on WoW: Forever over N looted corpses\n"
                                       "-- (Drop Tables contributors, https://github.com/valcheffnet/DropTables, CC BY-SA 4.0).\n"
                                       "WhatItDropsMeasured = WhatItDropsMeasured or {}\nlocal m = WhatItDropsMeasured\n") if measured else "")
        if early:
            head += ("-- e[npc]={N,item,...}: those items' chances are early WoW: Forever numbers over only N corpses\n"
                     "-- (LibForeverLoot, https://github.com/Danpiel/LibForeverLoot, with data from Efficient Games, CC BY 4.0;\n"
                     "-- Drop Tables). N=0: no chance known. A chance of 0 in d means it drops but the chance is unknown.\n"
                     "WhatItDropsEarly = WhatItDropsEarly or {}\nlocal e = WhatItDropsEarly\n")
        with open(os.path.join(d, "WhatItDrops_%s%s.lua" % (p, suffix)), "w", encoding="utf-8", newline="\n") as f:
            f.write(head + "\n".join(buf[p]) + "\n")
        print("  WhatItDrops_%-16s %5d npcs" % (p, len(buf[p])))

    print("Writing names ...")
    data = os.path.join(addons, "WhatItDrops", "Data", "Forever" if vanilla else "")
    os.makedirs(data, exist_ok=True)
    out = [
        "-- AUTO-GENERATED by tools/generate-from-cmangos.py -- do not edit.",
        "-- Item names+quality and creature names from the CMaNGOS %s (GPL v3)." % db_name
        + (" Forever-only items and creatures from ForeverDB (GPL v3)." if overlay else ""),
        "-- Retail has its own data (WhatItDrops_Retail); these tables are Classic-only.",
        "if WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then return end",
        "WhatItDropsDataSource = %s" % lua_str((SOURCE_OVERLAY + (" + LibForeverLoot" if boss_data else "")) if overlay else SOURCE[vanilla]),
        "WhatItDropsItemName = {",
    ]
    for g in gather.values():
        item_ids.update(g)
    for g in obj_tables:
        item_ids.update(g)
    out += ["[%d]=%s," % (i, lua_str(items[i]["name"])) for i in sorted(item_ids)]
    out += ["}", "WhatItDropsItemQuality = {"]
    out += ["[%d]=%d," % (i, items[i]["Quality"]) for i in sorted(item_ids)]
    out += ["}", "WhatItDropsNpcName = {"]
    out += ["[%d]=%s," % (e, lua_str(tmpl[e]["Name"])) for e in sorted(set(npc_rows) | set(gather)) if tmpl[e]["Name"]]
    out += ["}"]
    with open(os.path.join(data, "WhatItDropsItems.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("  %d items, %d npcs" % (len(item_ids), len(npc_rows)))

    print("Writing bosses ...")
    by_map = collections.defaultdict(set)
    inst_npcs = collections.defaultdict(set)
    for entry, maps in spawn_maps.items():
        if entry not in npc_rows:
            continue
        for m in maps:
            if m not in CONTINENTS:
                inst_npcs[m].add(entry)
        spec = npc_rows[entry][0]
        best = max((items[i]["Quality"] for i in spec), default=0)
        for m, n in maps.items():
            if m in CONTINENTS:
                continue
            if (n == 1 and best >= 3) or tmpl[entry]["Rank"] == 3:
                by_map[m].add(entry)
    for m, ids in boss_maps.items():
        by_map[m].update(ids)
    out = [
        "-- AUTO-GENERATED by tools/generate-from-cmangos.py -- do not edit.",
        "-- Instance map id -> boss NPC ids. Heuristic: single-spawn rare+ dropper, or Rank 3."
        + (" Plus LibForeverLoot's bosses (MIT)." if boss_data else ""),
        "-- Retail has its own data (WhatItDrops_Retail); these tables are Classic-only.",
        "if WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then return end",
        "WhatItDropsInstanceBoss = {",
    ]
    bosses = 0
    for m in sorted(by_map):
        ids = sorted(by_map[m])
        bosses += len(ids)
        out.append("[%d]={%s}," % (m, ",".join(map(str, ids))))
    out.append("}")
    # every creature with loot in each instance: in dungeons the client hides which creature is
    # targeted, so the loot window offers this list instead
    out.append("WhatItDropsInstanceNpc = {")
    for m in sorted(inst_npcs):
        out.append("[%d]={%s}," % (m, ",".join(map(str, sorted(inst_npcs[m])))))
    out.append("}")
    with open(os.path.join(data, "WhatItDropsBosses.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("  %d instance maps, %d bosses" % (len(by_map), bosses))

    print("Writing quest items ...")
    quest = sorted(i for i in item_ids if items[i]["class"] == QUEST_CLASS)
    quests_for = collections.defaultdict(set)
    quests_using = collections.defaultdict(set)       # also the items a quest has you collect on the way
    races = {}
    src = ["ReqSourceId1", "ReqSourceId2", "ReqSourceId3", "ReqSourceId4"]
    for r in t.rows(sql, "quest_template", ["entry", "RequiredRaces", "ReqItemId1", "ReqItemId2", "ReqItemId3", "ReqItemId4"] + src):
        races[r["entry"]] = r["RequiredRaces"]
        for k in ("ReqItemId1", "ReqItemId2", "ReqItemId3", "ReqItemId4"):
            if r[k]:
                quests_for[r[k]].add(r["entry"])
        for k in ("ReqItemId1", "ReqItemId2", "ReqItemId3", "ReqItemId4", *src):
            if r[k]:
                quests_using[r[k]].add(r["entry"])
    if overlay:
        for it, qs in overlay.quest_items().items():
            quests_for[it].update(qs)
            quests_using[it].update(qs)
        for it in list(quests_for):
            quests_for[it] -= overlay.nyi_quests
        for it in list(quests_using):
            quests_using[it] -= overlay.nyi_quests

    def quest_side(q):
        # Forever's own word on its quests when it has one
        if overlay and overlay.knows_quest(q):
            return overlay.quest_side(q)
        return forever_overlay.race_side(races.get(q))
    sides = cmangos_objects.item_sides({i: items[i] for i in item_ids}, lambda i: quests_using.get(i, ()), quest_side)
    out = [
        "-- AUTO-GENERATED by tools/generate-from-cmangos.py -- do not edit.",
        "-- Item ids that are Quest-class (item_template.class==12). Used to flag quest drops.",
        "-- Retail has its own data (WhatItDrops_Retail); these tables are Classic-only.",
        "if WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then return end",
        "WhatItDropsQuestItem = {",
    ] + ["[%d]=1," % i for i in quest] + ["}"]
    out += ["-- quest item -> the quests that need it (a drop can be hidden once all of them are done)",
            "WhatItDropsQuestFor = {"]
    out += ["[%d]={%s}," % (i, ",".join(map(str, sorted(quests_for[i])))) for i in quest if quests_for.get(i)]
    out += ["}", "-- items for one faction only (its races, or every quest that needs the item): A or H",
            "WhatItDropsItemSide = {"]
    out += ['[%d]="%s",' % (i, sides[i]) for i in sorted(sides)]
    out += ["}"]
    with open(os.path.join(data, "WhatItDropsQuestItems.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("  %d quest items, %d with their quests; %d items for one faction (%d Alliance, %d Horde)" % (
        len(quest), sum(1 for i in quest if quests_for.get(i)), len(sides),
        sum(1 for s in sides.values() if s == "A"), sum(1 for s in sides.values() if s == "H")))

    print("Writing containers ...")
    credit = (" and object names in each language from ForeverDB (GPL v3)" if obj_alias else "")
    with open(os.path.join(data, "WhatItDropsObjects.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write(cmangos_objects.lua(obj_tables, obj_by_name, obj_alias, db_name, credit))
    placed = sum(1 for v in obj_by_name.values() if not isinstance(v, int))
    print("  %d objects, %d names (%d told apart by where they spawn), %d loot tables, aliases in %d languages" % (
        len(obj_loot), len(obj_by_name), placed, len(obj_tables), len(obj_alias)))

    print("Writing gathering ...")
    # identical tables (every level-40 beast gives the same leathers) are written once
    tables, of = {}, {}
    for entry in sorted(gather):
        key = tuple(sorted(gather[entry].items(), key=lambda kv: (-kv[1], kv[0])))
        key = tuple((i, fmt(p)) for i, p in key)
        of[entry] = tables.setdefault(key, len(tables) + 1)
    out = [
        "-- AUTO-GENERATED by tools/generate-from-cmangos.py -- do not edit.",
        "-- What gathering a corpse gives, from the CMaNGOS %s (GPL v3) skinning tables%s." % (
            db_name, "; measured on WoW: Forever where enough corpses were skinned (Drop Tables contributors, "
                     "https://github.com/valcheffnet/DropTables, CC BY-SA 4.0)" if overlay else ""),
        "-- WhatItDropsSkinTable[t]={item,pct,...}; WhatItDropsSkinOf[npc]=t; WhatItDropsSkinKind[npc]=h/m/e",
        "-- (herbalism, mining, engineering; skinning when absent).",
        "if WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then return end",
        "WhatItDropsSkinTable = {",
    ]
    for key, n in sorted(tables.items(), key=lambda kv: kv[1]):
        out.append("[%d]={%s}," % (n, ",".join("%d,%s" % kv for kv in key)))
    out += ["}", "WhatItDropsSkinOf = {"]
    out += ["[%d]=%d," % (e, of[e]) for e in sorted(of)]
    out += ["}", "WhatItDropsSkinKind = {"]
    out += ['[%d]="%s",' % (e, gather_kind[e]) for e in sorted(gather_kind)]
    out += ["}"]
    with open(os.path.join(data, "WhatItDropsSkinning.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("  %d creatures, %d distinct tables" % (len(of), len(tables)))
    if overlay:
        with open(os.path.join(data, "LICENSE-DATA.txt"), "w", encoding="utf-8", newline="\n") as f:
            f.write(overlay.licence_text(boss_data.licence_text() if boss_data else ""))
        print("  wrote Data/Forever/LICENSE-DATA.txt (credits and notices of the Forever sources)")
    print("Done.")


if __name__ == "__main__":
    argv, args, opts = sys.argv[1:], [], {}
    while argv:
        a = argv.pop(0)
        if a == "--vanilla":
            opts["vanilla"] = True
        elif a in ("--droptables", "--foreverdb", "--bosses") and argv:
            opts[a[2:]] = argv.pop(0)
        elif a.startswith("--"):
            sys.exit(__doc__)
        else:
            args.append(a)
    if len(args) != 2 or (("droptables" in opts) != ("foreverdb" in opts)) or ("bosses" in opts and "droptables" not in opts):
        sys.exit(__doc__)
    main(args[0], args[1], **opts)
