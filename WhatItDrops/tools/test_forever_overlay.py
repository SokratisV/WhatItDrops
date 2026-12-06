"""Tests for forever_overlay.py (DEV ONLY):  python tools/test_forever_overlay.py

Builds a tiny Drop Tables file and a tiny ForeverDB file and checks each overlay rule.
"""
import json
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import forever_overlay as fo  # noqa: E402

fails = []


def check(cond, msg):
    if not cond:
        fails.append(msg)


def mob(kills, lootable, opened, items, skins=None, name=None):
    m = {"buckets": {"1": {"kills": kills, "lootable": lootable, "opened": opened,
                           "items": {str(i): {"drops": d} for i, d in items.items()}}}}
    if skins:
        m["skins"] = {"skinned": skins[0], "items": {str(i): {"drops": d} for i, d in skins[1].items()}}
    if name:
        m["name"] = name
    return m


dt = {"attribution": "test", "mobs": {
    # 100 kills, all lootable and opened: 100 corpses
    "10": mob(100, 100, 100, {501: 20, 502: 40, 777: 30, 778: 30, 900: 10, 555: 50},
              skins=(12, {2318: 12, 2934: 3})),
    # too few corpses to be trusted
    "11": mob(10, 10, 10, {501: 9}, skins=(5, {2318: 5})),
    # a creature only Forever has
    "20": mob(40, 40, 40, {800: 20}, name="Roiling Winds DT"),
    # half the kills leave no loot: chance = 0.5 * drops/opened
    "12": mob(200, 100, 100, {501: 50}),
}}
fdb = {"item": {"800": ["Depleted Windstone", 1, 0], "555": ["Some Quest Thing", 1, 0, None, 12]},
       "npc": {"20": ["Roiling Winds", None, 2, 3, None]},
       "nyi": {"i666": 1, "q9001": 1},
       "qx": {"300": [None, None, None, None, None, None, None, None, None, [555]],
              "9001": [None, None, None, None, None, None, None, None, None, [555]],
              # faction above bit 32 (1 Alliance, 2 Horde), races below it
              "301": [(1 << 32) | 77], "302": [(2 << 32) | 178], "303": [8], "304": [0], "305": [255]},
       "loc": {"deDE": {"obj": {"2843": "Ramponierte Truhe"}, "item": {}}, "enUS": {"item": {}}},
       "meta": {"build": "test"}}
tmp = tempfile.mkdtemp()
pdt, pfdb = os.path.join(tmp, "dt.json"), os.path.join(tmp, "fdb.json")
json.dump(dt, open(pdt, "w", encoding="utf-8"))
json.dump(fdb, open(pfdb, "w", encoding="utf-8"))
ov = fo.Overlay(pdt, pfdb)

items = {501: {"name": "A", "Quality": 1, "class": 0}, 502: {"name": "B", "Quality": 1, "class": 0},
         503: {"name": "C", "Quality": 2, "class": 0}, 504: {"name": "D", "Quality": 2, "class": 0},
         505: {"name": "Q", "Quality": 1, "class": 12}, 777: {"name": "W", "Quality": 2, "class": 0},
         666: {"name": "NYI", "Quality": 4, "class": 0},
         555: {"name": "Q2", "Quality": 1, "class": 12}, 778: {"name": "W2", "Quality": 2, "class": 0}}
npc_rows = {
    # 501 measured -> replaced; 503 at 30% never seen in 100 corpses -> gone; 504 at 1% never seen -> kept;
    # 505 quest item, never seen -> kept as it is; 666 never implemented -> removed
    10: ({501: 5.0, 503: 30.0, 504: 1.0, 505: 80.0, 666: 2.0}, {777: 0.5}),
    11: ({501: 5.0}, {}),
    12: ({501: 10.0}, {}),
}
quest = lambda i: items.get(i, {}).get("class") == 12
measured, new_names, stats = ov.apply(npc_rows, items, quest, world_items={777, 778})
s10 = npc_rows[10][0]
check(abs(s10[501] - 20.0) < 1e-6, "a measured drop did not replace the CMaNGOS chance: %r" % s10.get(501))
check(503 not in s10, "a 30% drop never seen in 100 corpses was kept")
check(abs(s10.get(504, 0) - 1.0) < 1e-6, "a 1% drop never seen in 100 corpses was dropped (that is not unlikely)")
check(abs(s10.get(505, 0) - 80.0) < 1e-6, "a quest item's chance was touched")
check(666 not in s10, "a never-implemented item was kept")
check(abs(s10.get(502, 0) - 40.0) < 1e-6, "a measured drop CMaNGOS lacks was not added")
check(777 not in s10 and 778 not in s10, "a world-pool item was added as a creature drop")
check(900 not in s10, "an item with no name anywhere was added")
check(555 not in s10, "a quest item measured on players without the quest was added")
check(npc_rows[11][0] == {501: 5.0}, "a creature with too few corpses was changed: %r" % (npc_rows[11][0],))
check(11 not in measured and measured.get(10) == 100, "the measured corpse counts are wrong: %r" % (measured,))
check(abs(npc_rows[12][0][501] - 25.0) < 1e-6, "empty corpses were not counted in: %r" % npc_rows[12][0].get(501))
check(new_names == {20: "Roiling Winds"}, "the creature only Forever has was not added by its ForeverDB name: %r" % (new_names,))
check(abs(npc_rows.get(20, ({}, {}))[0].get(800, 0) - 50.0) < 1e-6, "the Forever-only creature's drop is wrong")
check(items.get(800, {}).get("name") == "Depleted Windstone", "the Forever-only item did not get its name")
sk = ov.skinning(10)
check(sk and abs(sk[2318] - 100.0) < 1e-6 and abs(sk[2934] - 25.0) < 1e-6, "measured skinning is wrong: %r" % (sk,))
check(ov.skinning(11) is None, "skinning from 5 corpses was trusted")
qi = ov.quest_items()
check(qi.get(555) == {300}, "Forever's quest objectives are wrong (a never-implemented quest must not count): %r" % (qi.get(555),))

check([ov.quest_side(q) for q in (301, 302, 303, 304, 305, 999)] == ["A", "H", "A", None, None, None],
      "Forever quest factions: %r" % [ov.quest_side(q) for q in (301, 302, 303, 304, 305, 999)])
check(ov.knows_quest(304) and not ov.knows_quest(999), "knows_quest is wrong")
check(ov.obj_loc == {"deDE": {2843: "Ramponierte Truhe"}}, "object names by language: %r" % (ov.obj_loc,))

for f in fails:
    print("FAIL", f)
print("OK" if not fails else "%d failure(s)" % len(fails))
sys.exit(1 if fails else 0)
