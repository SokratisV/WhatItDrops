"""Tests for cmangos_objects.py (DEV ONLY):  python tools/test_cmangos_objects.py"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cmangos_objects as co  # noqa: E402
from forever_overlay import race_side  # noqa: E402

fails = []


def check(cond, msg):
    if not cond:
        fails.append(msg)


# ---- race masks
check(race_side(77) == "A" and race_side(1101) == "A" and race_side(8) == "A", "Alliance masks")
check(race_side(178) == "H" and race_side(690) == "H" and race_side(512) == "H", "Horde masks")
check(race_side(0) is None and race_side(-1) is None and race_side(255) is None and race_side(1791) is None, "masks for everyone")

# ---- containers by name
tmpl = {
    1: ("Battered Chest", 10), 2: ("Battered Chest", 11), 3: ("Battered Chest", 12),   # 3: same loot as 1
    4: ("Copper Vein", 20), 5: ("Copper Vein", 21),          # different loot, different maps
    6: ("Solid Chest", 30), 7: ("Solid Chest", 31),          # 7 is never placed in the world
    8: ("Herb", 40),
}
loot = {10: {100: 50.0}, 11: {200: 25.0}, 12: {100: 50.0}, 20: {300: 100.0}, 21: {301: 100.0},
        30: {400: 10.0}, 31: {401: 10.0}, 40: {500: 100.0}}
obj_loot = co.resolve(tmpl, lambda lid: loot[lid])
check(set(obj_loot) == set(tmpl), "resolve lost a container")
spawns = {
    1: [(0, 0.0, 0.0), (0, 5.0, 5.0), (0, 100.0, 100.0)],    # (5,5) is within GRID of (0,0): one point
    2: [(0, 1000.0, 1000.0)],
    3: [(1, 50.0, 50.0)],
    4: [(0, 1.0, 1.0), (0, 2000.0, 2000.0)],
    5: [(36, 3.0, 3.0)],
    6: [(1, 7.0, 7.0)],
    8: [(0, 9.0, 9.0)],
}
tbl, by_name = co.index(tmpl, obj_loot, spawns)
tables = tbl.list
check(isinstance(by_name["Herb"], int), "a name with one loot table should point straight at it")
check(isinstance(by_name["Solid Chest"], int) and tables[by_name["Solid Chest"] - 1] == {400: 10.0},
      "an object never placed in the world made its name ambiguous")
bc = by_name["Battered Chest"]
check(isinstance(bc, list), "differing loot under one name should list places")
t100 = next(no for no, tb in enumerate(tables, 1) if tb == {100: 50.0})
t200 = next(no for no, tb in enumerate(tables, 1) if tb == {200: 25.0})
check(sum(1 for tb in tables if tb == {100: 50.0}) == 1, "identical loot tables were not shared")
groups = {(no, m): pts for no, m, pts in bc}
check(set(groups) == {(t100, 0), (t200, 0), (t100, 1)}, "Battered Chest places: %r" % sorted(groups))
check(groups[(t100, 0)] == [(0.0, 0.0), (100.0, 100.0)], "spawn points not thinned to the grid: %r" % groups.get((t100, 0)))
check(groups[(t100, 1)] == [], "the only table on its map kept points it does not need")
check(bc[0][:2] == (t100, 0), "the places are not listed most-spawned first: %r" % (bc[0][:2],))
cv = by_name["Copper Vein"]
check(all(pts == [] for _, _, pts in cv), "tables on different maps kept spawn points")

# ---- the Lua it writes
n_tables = len(tables)
loc = co.localized(tmpl, obj_loot, spawns, {
    "deDE": {1: "Ramponierte Truhe", 2: "Ramponierte Truhe", 4: "Kupfervorkommen", 8: "Kraut"},
    # one French name for a herb and a vein; the vein's other object (5) keeps an untranslated name
    "frFR": {4: "Truc", 8: "Truc"},
    "enUS": {8: "Herb"}}, tbl)
de_alias, de_own = loc.get("deDE", ({}, {}))
check(de_alias.get("Ramponierte Truhe") == "Battered Chest", "a translated name was not mapped")
check(de_alias.get("Kraut") == "Herb" and not de_own, "German names: %r" % (loc.get("deDE"),))
fr_alias, fr_own = loc.get("frFR", ({}, {}))
check("Truc" not in fr_alias, "a translated name standing for two English names was aliased to one")
truc = fr_own.get("Truc")
check(isinstance(truc, list) and {no for no, _, _ in truc} == {tbl.no({300: 100.0}), tbl.no({301: 100.0}), tbl.no({500: 100.0})},
      "a shared translated name does not cover every object it may mean: %r" % (truc,))
check(len(tables) == n_tables, "the translated names added loot tables of their own")
check("enUS" not in loc, "an alias equal to the English name was written")
src = co.lua(tables, by_name, loc, "classic-db")
check('["Herb"]=%d,' % by_name["Herb"] in src, "the single-table name is not in the Lua")
check("{%d,1}" % t100 in src, "a place without points is not written as {table,map}")
check('if loc == "deDE" then' in src and '["Kupfervorkommen"]="Copper Vein"' in src, "the aliases are not in the Lua")
check('\tWhatItDropsObject["Truc"]={' in src, "a shared translated name has no entry of its own in the Lua")
check(src.count("{") == src.count("}"), "unbalanced braces in the Lua")

# ---- items of one faction
items = {
    1: {"AllowableRace": 77, "class": 4},                      # Alliance races only
    2: {"AllowableRace": -1, "class": 12},                     # quest item, Horde quests only
    3: {"AllowableRace": -1, "class": 12},                     # one Alliance and one shared quest
    4: {"AllowableRace": -1, "class": 7},                      # a trade good some Horde quest wants
    5: {"AllowableRace": -1, "class": 15, "bonding": 4},       # quest-bound junk, Alliance quest
    6: {"AllowableRace": -1, "class": 15, "startquest": 900},  # starts a Horde quest
    7: {"AllowableRace": -1, "class": 12},                     # quest item no quest needs
}
need = {2: {800, 801}, 3: {810, 811}, 4: {800}, 5: {820}}
side = {800: "H", 801: "H", 810: "A", 811: None, 820: "A", 900: "H"}
sides = co.item_sides(items, lambda i: need.get(i, ()), lambda q: side.get(q))
check(sides == {1: "A", 2: "H", 5: "A", 6: "H"}, "item sides: %r" % sides)

if fails:
    print("FAILED:\n  " + "\n  ".join(fails))
    sys.exit(1)
print("OK")
