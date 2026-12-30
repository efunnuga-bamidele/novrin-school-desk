"""Makes SchoolCoreTests/averages.json: random small schools with their results,
counted a second time, straight from docs/design.md, section 3, with Python's fractions.
It shares nothing with the Swift code. Run: python3 averages.py"""
import json, random
from fractions import Fraction as F
from math import floor
from pathlib import Path

R = random.Random(20261230)
NAMES = ["Tests", "Exam", "Homework", "Project"]

def rounded(x, places):
    k = 10 ** places
    return floor(x * k + F(1, 2)) * 100 // k      # hundredths

def counting(names):
    return {"zero": R.random() < .5, "parts": [{"name": n, "weight": R.choice([1000, 2000, 2500, 4000, 6000, 3333]), "byPoints": R.random() < .3} for n in names]}

def case(hard=False):
    names = R.sample(NAMES, R.randint(1, 3))
    countings = [counting(names), counting(R.sample(names, len(names)) if R.random() < .85 else R.sample(NAMES, 2))]
    places = [R.randint(0, 2), R.randint(0, 2)]
    pupils, courses = [], []
    for _ in range(R.randint(2, 6)):
        move = R.choice([None, None, R.randint(10, 80)])
        a = R.randint(0, 1)
        pupils.append([[a, 0, None]] if move is None else [[a, 0, move - 1], [1 - a, move, None]])
    for k in range(2):
        for s in range(3):
            if k == 1 and s == 2 and R.random() < .6: continue
            c = {"klass": k, "subject": s, "counting": R.choice([0, 0, 1]), "weight": R.choice([100, 100, 200, 150, 0]), "without": [p for p in range(len(pupils)) if R.random() < .08], "works": []}
            parts = countings[c["counting"]]["parts"]
            for _ in range(14 if hard else R.randint(0, 5)):
                w = {"part": R.randrange(len(parts)), "day": R.randint(0, 90), "highest": R.randint(3000, 9999) if hard else R.choice([1000, 2000, 2500, 6000, 700, 10000, 1300]), "weight": R.choice([100, 100, 100, 200, 50, 0]), "marks": {}}
                for p, stays in enumerate(pupils):
                    here = any(x[0] == k and x[1] <= w["day"] and (x[2] is None or w["day"] <= x[2]) for x in stays)
                    if R.random() < (.9 if here and p not in c["without"] else .04):
                        r = R.random()
                        w["marks"][p] = "m" if r < .1 else "e" if r < .2 else 0 if r < .25 else R.choice([R.randint(0, w["highest"]), R.randint(0, w["highest"] // 50) * 50])
                c["works"].append(w)
            courses.append(c)
    return {"countings": countings, "places": places, "pupils": pupils, "courses": courses}

def subject(z, p, s):
    stays = z["pupils"][p]
    home = stays[-1][0]
    mine = [c for c in z["courses"] if c["subject"] == s]
    entered = lambda c: any(p in w["marks"] for w in c["works"])
    h = next((c for c in mine if c["klass"] == home and (p not in c["without"] or entered(c))), None)
    if h is None:                                   # only elsewhere: the latest class of the pupil that has it
        order = [x[0] for x in reversed(stays)]
        rest = sorted((c for c in mine if c["klass"] != home and entered(c)), key=lambda c: order.index(c["klass"]) if c["klass"] in order else 99)
        if not rest: return None
        h = rest[0]
    count = z["countings"][h["counting"]]
    bags = {q["name"]: [] for q in count["parts"]}
    open_, lost = False, False
    for c in mine:
        for w in c["works"]:
            m = w["marks"].get(p)
            if m is None and (p in c["without"] or not any(x[0] == c["klass"] and x[1] <= w["day"] and (x[2] is None or w["day"] <= x[2]) for x in stays)): continue
            name = z["countings"][c["counting"]]["parts"][w["part"]]["name"]
            if name not in bags:
                if m != "e" and w["weight"] > 0: lost = True
                continue
            if w["weight"] == 0: continue
            if m is None: open_ = True
            elif m == "e" or (m == "m" and not count["zero"]): pass
            else: bags[name].append((w["weight"], 0 if m == "m" else m, w["highest"]))
    if lost: return {"weight": h["weight"], "trouble": True, "full": False}
    top, low, full = F(0), 0, not open_
    for q in count["parts"]:
        b = bags[q["name"]]
        if not b: full = False; continue
        v = F(sum(x[1] for x in b), sum(x[2] for x in b)) if q["byPoints"] else sum((F(w * n, d) for w, n, d in b), F(0)) / sum(x[0] for x in b)
        top += v * q["weight"]; low += q["weight"]
    return {"weight": h["weight"], "exact": 100 * top / low if low else None, "full": full and low > 0}

def solve(z):
    out = []
    for p in range(len(z["pupils"])):
        home = z["pupils"][p][-1][0]
        rs = {s: subject(z, p, s) for s in range(3)}
        rs = {s: r for s, r in rs.items() if r}
        used = [r for r in rs.values() if r["weight"] > 0]
        have = [r for r in used if r.get("exact") is not None]
        o = sum((r["exact"] * r["weight"] for r in have), F(0)) / sum(r["weight"] for r in have) if have else None
        out.append({"home": home, "subjects": rs, "overall": {"exact": o, "full": bool(have) and all(r["full"] for r in used)}})
    for x in out:
        k = z["places"][x["home"]]
        for r in list(x["subjects"].values()) + [x["overall"]]:
            e = r.get("exact")
            r["rounded"] = None if e is None else rounded(e, k)
            r["exact"] = None if e is None or max(e.numerator, e.denominator) >= 2 ** 62 else [e.numerator, e.denominator]
    for x in out:
        all_ = [y["overall"]["rounded"] for y in out if y["home"] == x["home"] and y["overall"]["full"]]
        x["position"] = 1 + sum(q > x["overall"]["rounded"] for q in all_) if x["overall"]["full"] else None
        x["of"] = len(all_)
    return out

cases = []
for n in range(620):
    z = case(n >= 600); z["results"] = solve(z)
    cases.append(z)
Path(__file__).with_name("SchoolCoreTests").joinpath("averages.json").write_text(json.dumps(cases, separators=(",", ":")))
rs = [r for z in cases for x in z["results"] for r in x["subjects"].values()]
print(len(cases), "schools,", len(rs), "results,", sum(r["full"] for r in rs), "full,", sum(r.get("trouble", False) for r in rs), "without average,", sum(r["rounded"] is not None and r["exact"] is None for r in rs), "large,", sum(1 for z in cases for x in z["results"] if x["position"]), "positions")
