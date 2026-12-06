"""Chests, herbs and ore veins, and the faction an item is for (DEV ONLY).

Containers: gameobject_template rows of type 3 (chest; herb nodes and mineral veins are chests
too) name a gameobject_loot_template entry in data1, rolled like any other loot table. The addon
finds a container by the name its tooltip shows, so the data is keyed by name:

  * every object of a name that rolls the same loot: the name points at that one loot table;
  * objects of one name that roll different loot (a Battered Chest in Elwynn is not one in the
    Barrens): the name gets each table with the map it spawns on, plus the spawn points where
    two of the tables share a map; the addon takes the one spawned nearest the player.

Faction: an item is for one faction when its AllowableRace holds only that faction's races, or,
for quest items, when every quest that needs it (or that it starts) is for that faction.
"""
import collections
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tdbparse as t  # noqa: E402
from forever_overlay import race_side  # noqa: E402

CHEST = 3
GRID = 40                 # spawn points closer than this (yards) to one already kept add nothing
QUEST_CLASS, QUEST_BONDING = 12, 4


def fmt(p):
    return "%g" % round(p, 2)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").strip() + '"'


def read(sql):
    """-> (templates {entry: (name, loot id)}, spawns {entry: [(map, x, y)]}) of the containers."""
    tmpl = {}
    for r in t.rows(sql, "gameobject_template", ["entry", "type", "name", "data1"]):
        if r["type"] == CHEST and r["data1"] and r["data1"] > 0 and r["name"]:
            tmpl[r["entry"]] = (r["name"], r["data1"])
    spawns = collections.defaultdict(list)
    pos = {}
    for r in t.rows(sql, "gameobject", ["guid", "id", "map", "position_x", "position_y"]):
        p = (r["map"], float(r["position_x"]), float(r["position_y"]))
        pos[r["guid"]] = (r["id"], p)
        if r["id"] in tmpl:
            spawns[r["id"]].append(p)
    # a spawn point can hold one of several objects (herbs and veins share points this way)
    for r in t.rows(sql, "gameobject_spawn_entry", ["guid", "entry"]):
        got = pos.get(r["guid"])
        if got and r["entry"] in tmpl and r["entry"] != got[0]:
            spawns[r["entry"]].append(got[1])
    return tmpl, spawns


def resolve(tmpl, loot_of):
    """loot_of(loot id) -> {item: pct}. -> {entry: {item: pct}} for the containers that give anything."""
    cache, out = {}, {}
    for e, (_, lid) in tmpl.items():
        if lid not in cache:
            cache[lid] = loot_of(lid)
        if cache[lid]:
            out[e] = cache[lid]
    return out


class Tables:
    """The distinct loot tables, numbered from 1 in the order first met (identical ones shared)."""
    def __init__(self):
        self.list, self._no = [], {}

    def no(self, loot):
        key = tuple(sorted((i, fmt(p)) for i, p in loot.items()))
        if key not in self._no:
            self.list.append(dict(loot))
            self._no[key] = len(self.list)
        return self._no[key]


def index(tmpl, obj_loot, spawns, tables=None):
    """-> (Tables, by_name {name: table no. | [(table no., map, [x, y, ...]), ...]}).

    Places are listed most spawns first, so a client that cannot say where the player is takes the
    most common one."""
    tables = tables or Tables()
    table_no = tables.no
    names = collections.defaultdict(list)
    for e in sorted(obj_loot):
        names[tmpl[e][0]].append(e)
    by_name = {}
    for name, entries in sorted(names.items()):
        spawned = [e for e in entries if spawns.get(e)]
        entries = spawned or entries           # an object never placed in the world can't be hovered
        nos = {e: table_no(obj_loot[e]) for e in entries}
        if len(set(nos.values())) == 1:
            by_name[name] = nos[entries[0]]
            continue
        places = collections.defaultdict(list)     # (table, map) -> points
        for e in entries:
            for m, x, y in spawns.get(e, []):
                pts = places[(nos[e], m)]
                if not any(abs(x - px) < GRID and abs(y - py) < GRID for px, py in pts):
                    pts.append((x, y))
        # on a map where only one of the tables spawns, the map alone tells: no points needed
        tables_on = collections.Counter(m for (_, m) in places)
        count = {k: len(v) for k, v in places.items()}
        for (no, m), pts in places.items():
            if tables_on[m] == 1:
                del pts[:]
        by_name[name] = sorted(((no, m, pts) for (no, m), pts in places.items()),
                               key=lambda g: (-count[(g[0], g[1])], g[0], g[1]))
    return tables, by_name


def localized(tmpl, obj_loot, spawns, loc_names, tables):
    """loc_names {locale: {entry: name}} -> {locale: (alias, own)} for the containers whose name in
    that language differs from the English one: alias {that name: English name} when the name stands
    for one English name; own {that name: by_name value} when it stands for several (German calls
    both the Battered and the Tattered Chest "Ramponierte Truhe"), indexed like the English names."""
    out = {}
    for loc, names in sorted(loc_names.items()):
        by_loc = collections.defaultdict(set)
        for e in obj_loot:
            n = names.get(e)
            if n and n != tmpl[e][0]:
                by_loc[n].add(e)
        alias, shared = {}, {}
        for n, es in by_loc.items():
            ens = {tmpl[e][0] for e in es}
            if len(ens) == 1:
                alias[n] = ens.pop()
            else:
                # every object the name may mean: the ones called so, and the others of their English names
                for e in obj_loot:
                    if tmpl[e][0] in ens:
                        shared[e] = (n, tmpl[e][1])
        own = {}
        if shared:
            _, own = index(shared, {e: obj_loot[e] for e in shared}, spawns, tables)
        if alias or own:
            out[loc] = (alias, own)
    return out


def _value(v):
    if isinstance(v, int):
        return "%d" % v
    groups = ["{%d,%d%s}" % (no, m, "".join(",%d,%d" % (round(x), round(y)) for x, y in pts)) for no, m, pts in v]
    return "{%s}" % ",".join(groups)


def lua(tables, by_name, loc, db_name, extra_credit=""):
    out = [
        "-- AUTO-GENERATED by tools/generate-from-cmangos.py -- do not edit.",
        "-- What chests, herbs and veins give, from the CMaNGOS %s (GPL v3)%s." % (db_name, extra_credit),
        "-- WhatItDropsObjLoot[t]={item,pct,...}; WhatItDropsObject[name]=t, or, for a name whose objects",
        "-- give different loot in different places, {{t,map,x,y,x,y,...},...} (world coordinates).",
        "-- WhatItDropsObjAlias: the client's own name of an object -> its English name (a name standing",
        "-- for several English ones gets an entry of its own in WhatItDropsObject instead).",
        "if WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then return end",
        "WhatItDropsObjLoot = {",
    ]
    for n, loot in enumerate(tables, 1):
        rows = sorted(loot.items(), key=lambda kv: (-kv[1], kv[0]))
        out.append("[%d]={%s}," % (n, ",".join("%d,%s" % (i, fmt(p)) for i, p in rows)))
    out += ["}", "WhatItDropsObject = {"]
    for name, v in sorted(by_name.items()):
        if isinstance(v, int):
            out.append("[%s]=%d," % (lua_str(name), v))
        else:
            out.append("[%s]=%s," % (lua_str(name), _value(v)))
    out.append("}")
    if loc:
        out.append("local loc = GetLocale and GetLocale()")
        first = True
        for code, (alias, own) in sorted(loc.items()):
            out.append('%s loc == "%s" then' % ("if" if first else "elseif", code))
            first = False
            out.append("\tWhatItDropsObjAlias = {")
            out += ["\t[%s]=%s," % (lua_str(n), lua_str(en)) for n, en in sorted(alias.items())]
            out.append("\t}")
            out += ["\tWhatItDropsObject[%s]=%s" % (lua_str(n), _value(v)) for n, v in sorted(own.items())]
        out.append("end")
    return "\n".join(out) + "\n"


def item_sides(items, quests_of, quest_side):
    """items {id: row with AllowableRace, class, bonding, startquest}; quests_of(item) -> quests that
    need it; quest_side(q) -> "A"/"H"/None. -> {item: "A"/"H"} for the items of one faction only."""
    out = {}
    for i, r in items.items():
        s = race_side(r.get("AllowableRace"))
        if not s and (r.get("class") == QUEST_CLASS or r.get("bonding") == QUEST_BONDING or r.get("startquest")):
            qs = set(quests_of(i))
            if r.get("startquest"):
                qs.add(r["startquest"])
            sides = {quest_side(q) for q in qs}
            if len(sides) == 1:
                s = sides.pop()
        if s:
            out[i] = s
    return out
