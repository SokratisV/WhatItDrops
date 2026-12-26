"""Tests for forever_bosses.py (DEV ONLY):  python tools/test_forever_bosses.py

Builds tiny Drop Tables, ForeverDB and LibForeverLoot files and checks each gap-filling rule.
"""
import json
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import forever_bosses as fb  # noqa: E402
import forever_overlay as fo  # noqa: E402

fails = []


def check(cond, msg):
    if not cond:
        fails.append(msg)


def mob(n, items, lootable=None):
    return {"buckets": {"1": {"kills": n, "lootable": lootable or n, "opened": n,
                              "items": {str(i): {"drops": d} for i, d in items.items()}}}}


def boss(creatures, seen, loot, kind="boss", name="Encounter", **kw):
    return dict(kind=kind, name=name, creatures=creatures, seen=seen, loot=[list(x) for x in loot], **kw)


NEW = 200000
dt = {"attribution": "t", "mobs": {
    "20": mob(10, {NEW + 1: 4, NEW + 2: 1, NEW + 3: 2, 777: 5}),      # more corpses than LibForeverLoot's 4
    "21": mob(2, {NEW + 1: 1}),                                        # fewer than its 8
    "30": mob(1000, {501: 500, NEW + 7: 2}),                                        # measured
    "60": mob(10, {NEW + 1: 5}, lootable=5),
}}
fdb = {"item": {str(i): ["Item %d" % i, 3, 0, None, 4] for i in [501, 502, 503, 777] + list(range(NEW, NEW + 20))},
       "npc": {str(n): ["Creature %d" % n] for n in (20, 21, 22, 30, 40, 50, 51, 60, 70, 80, 81)},
       "nyi": {"i%d" % (NEW + 9): 1},
       "drop": {str(NEW + 4): [[20, 0], [40, 0]], "502": [[40, 0]], str(NEW + 11): [[51, 0]], str(NEW + 12): [[23, 0]]},
       "meta": {"build": "test"}}
fdb["item"][str(NEW + 8)] = ["Quest thing", 1, 0, None, 12]
lfl = {"build": 7, "creatures": {"23": {"name": "Named here"}}, "instances": [{"map": 3000, "bosses": [
    boss([20], 4, [(NEW + 1, 75), (NEW + 5, 25), (NEW + 8, 50), (NEW + 9, 50), (NEW + 4, 0), (NEW + 6, 0)]),
    boss([21], 8, [(NEW + 1, 25), (NEW + 8, 50)]),
    boss([22], 2, [(NEW + 1, 50)]),                                    # too few to show a chance
    boss([23], 0, [(NEW + 12, 0)]),                                    # only a name in LibForeverLoot
    boss([30], 2000, [(501, 20), (NEW + 1, 60), (NEW + 7, 60)]),
    boss([40], 6, [(501, 50), (503, 33.3), (777, 50), (502, 0), (NEW + 4, 0)]),   # CMaNGOS describes it
    boss([50, 51], 6, [(NEW + 10, 50), (NEW + 11, 50)]),
    boss([60], 3, [(NEW + 1, 33)]),
    boss([70], 9, [(NEW + 1, 50)], objects=[900]),                     # its loot is in a known chest
    boss([80], 9, [(NEW + 1, 50)], kind="trash"),
    boss([81], 9, [(NEW + 6, 0)]),                                     # nothing any other source confirms
]}]}
tmp = tempfile.mkdtemp()
paths = {}
for n, d in (("dt", dt), ("fdb", fdb), ("lfl", lfl)):
    paths[n] = os.path.join(tmp, n + ".json")
    json.dump(d, open(paths[n], "w", encoding="utf-8"))
ov = fo.Overlay(paths["dt"], paths["fdb"])
items = {i: {"name": "x", "Quality": 1, "class": 0} for i in (501, 502, 503, 777)}
quest = lambda i: items.get(i, {}).get("class") == 12
shared = {501: 10.0}
rows = {30: ({501: 50.0}, {}), 40: (shared, {}), 41: (shared, {})}
early, names, maps, stats = fb.Bosses(paths["lfl"], ov).apply(rows, items, {30: 1000}, quest, {777}, {900})

near = lambda a, b: a is not None and abs(a - b) < 1e-6
s = rows[20][0]
check(near(s.get(NEW + 1), 40), "the larger sample (Drop Tables) did not win: %r" % s.get(NEW + 1))
check(s.get(NEW + 5) == 0, "a drop only the smaller sample saw must have an unknown chance: %r" % s.get(NEW + 5))
check(s.get(NEW + 8) == 0, "a quest item got a chance: %r" % s.get(NEW + 8))
check(s.get(NEW + 4) == 0, "an unseen drop ForeverDB confirms is missing or has a chance: %r" % s.get(NEW + 4))
check(NEW + 6 not in s and 81 not in rows, "an unseen drop nobody else lists was used")
check(NEW + 9 not in s, "a never-implemented item was added")
check(near(s.get(NEW + 3), 20) and NEW + 2 not in s, "unlisted Drop Tables items: want those that dropped twice only")
check(777 not in s, "a world-pool item was added as a boss drop")
check(early.get(20) == (10, {NEW + 1, NEW + 3}), "the early marks are wrong: %r" % (early.get(20),))
check(near(rows[21][0].get(NEW + 1), 25) and early[21][0] == 8, "LibForeverLoot's larger sample did not win")
check(rows[21][0].get(NEW + 8) == 0, "a quest item players saw got a chance: %r" % rows[21][0].get(NEW + 8))
check(rows[22][0] == {NEW + 1: 0} and early[22] == (0, set()), "2 windows gave a chance: %r %r" % (rows[22], early[22]))
check(names.get(23) == "Named here", "the name LibForeverLoot knows was not used: %r" % names.get(23))
check(rows[30][0] == {501: 50.0, NEW + 1: 0} and 30 not in early, "a measured creature: %r" % (rows[30],))
check(near(rows[40][0][501], 10) and near(rows[40][0].get(503), 33.3), "a described creature: %r" % (rows[40],))
check(777 not in rows[40][0] and 502 not in rows[40][0] and rows[40][0].get(NEW + 4) == 0, "a described creature took the wrong unseen drops: %r" % (rows[40],))
check(rows[41][0] == {501: 10.0}, "a creature sharing the loot table was changed too: %r" % (rows[41],))
check(NEW + 11 not in rows[50][0] and NEW + 10 in rows[50][0] and near(rows[51][0].get(NEW + 11), 50), "the drops of a pair went to the wrong one")
check(near(rows[60][0][NEW + 1], 25), "empty corpses were not counted in: %r" % rows[60][0])
check(70 not in rows and 80 not in rows, "a chest encounter or trash was added")
check(maps == {3000: {20, 21, 22, 23, 30, 40, 50, 51, 60}}, "the boss list is wrong: %r" % (maps,))
text = ov.licence_text(fb.Bosses(paths["lfl"], ov).licence_text())
check(all(w in text for w in ("Danpiel", "Efficient Games", "CC BY 4.0", "Chain Reaction", "AllTheThings", "World of Warcraft and related")), "a credit is missing")
check("LibForeverLoot" not in ov.licence_text(), "the credit is there without the data")

for f in fails:
    print("FAIL", f)
print("OK" if not fails else "%d failure(s)" % len(fails))
sys.exit(1 if fails else 0)
