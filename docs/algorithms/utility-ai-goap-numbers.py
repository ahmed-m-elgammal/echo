"""Sanity model for the utility/GOAP doc: reproduces the numbers quoted in the worked example.

Not shipped code. Purpose: make sure the parameter table and the worked example
are arithmetically consistent before they go into the doc.
"""
import math
from itertools import count

# ---------- response curves ----------

def linear(x): return x

def quad(x, k=2.0): return x ** k

def logistic(x, k=10.0):
    return 1.0 / (1.0 + math.exp(-k * (x - 0.5)))

def step(x, t=0.5): return 0.0 if x < t else 1.0

def inverted(x): return 1.0 - x

def piecewise(x, pts):
    if x <= pts[0][0]: return pts[0][1]
    if x >= pts[-1][0]: return pts[-1][1]
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        if x0 <= x <= x1:
            t = (x - x0) / (x1 - x0)
            return y0 + t * (y1 - y0)
    return pts[-1][1]

OBLIGATION = [(0.0, 0.00), (0.25, 0.15), (0.5, 0.40), (0.75, 0.75), (1.0, 0.95)]

# ---------- scoring ----------

def score(axes):
    """axes: list of (name, raw_0_1, curve_fn, weight). Product, 0 vetoes, weight = exponent."""
    total = 1.0
    parts = []
    for name, raw, curve, w in axes:
        v = max(0.0, min(1.0, raw))
        c = max(0.0, min(1.0, curve(v)))
        contrib = c ** w
        parts.append((name, raw, c, w, contrib))
        total *= contrib
        if total == 0.0:
            break
    return total, parts

def show(title, goals):
    print(f"\n### {title}")
    rows = []
    for g, axes in goals.items():
        s, parts = score(axes)
        rows.append((g, s, parts))
    rows.sort(key=lambda r: -r[1])
    for g, s, parts in rows:
        print(f"  {g:<22} {s:.4f}")
        for name, raw, c, w, contrib in parts:
            print(f"      {name:<12} raw={raw:.2f} curve={c:.3f} w={w:.1f} -> {contrib:.3f}")

# ---------- Sami, 09:12 (42 min since the letter arrived, 48 min left on shift) ----------

def sami_0912(letter_at_hall=True):
    el = 42 / 120          # elapsed / lateness window
    left = 48 / 60         # shift remaining
    return {
        "deliver_letter": [
            ("obligation", el, lambda x: piecewise(x, OBLIGATION), 1.0),
            ("opportunity", 1.0 if letter_at_hall else 0.0, step, 1.0),
            ("confidence", 0.95, linear, 1.0),
            ("risk", 0.20, inverted, 1.0),
            ("social", 0.60, linear, 1.0),
        ],
        "finish_paperwork": [
            ("pressure", 1.0 - left, lambda x: quad(x, 2.0), 1.0),
            ("opportunity", 1.0, step, 1.0),
            ("confidence", 0.90, linear, 1.0),
        ],
        "chat_with_nadia": [
            ("pressure", 0.28, linear, 1.0),
            ("opportunity", 1.0, step, 1.0),
            ("confidence", 0.80, linear, 1.0),
            ("social", 0.50, linear, 1.0),
        ],
    }

def sami_0940(letter_at_hall=True):
    el = 58 / 120
    left = 20 / 60
    return {
        "deliver_letter": [
            ("obligation", el, lambda x: piecewise(x, OBLIGATION), 1.0),
            ("opportunity", 1.0 if letter_at_hall else 0.0, step, 1.0),
            ("confidence", 0.95, linear, 1.0),
            ("risk", 0.45, inverted, 1.0),
            ("social", 0.60, linear, 1.0),
        ],
        "finish_paperwork": [
            ("pressure", 1.0 - left, lambda x: quad(x, 2.0), 1.0),
            ("opportunity", 1.0, step, 1.0),
            ("confidence", 0.90, linear, 1.0),
        ],
        "chat_with_nadia": [
            ("pressure", 0.28, linear, 1.0),
            ("opportunity", 1.0, step, 1.0),
            ("confidence", 0.80, linear, 1.0),
            ("social", 0.50, linear, 1.0),
        ],
    }

def sami_after_move():
    """Player moved the letter from the hall tray to the shop counter at 09:12.
    Sami still believes it is in the tray: confidence stays high, opportunity collapses."""
    el = 42 / 120
    left = 48 / 60
    return {
        "deliver_letter": [
            ("obligation", el, lambda x: piecewise(x, OBLIGATION), 1.0),
            ("opportunity", 0.0, step, 1.0),
            ("confidence", 0.95, linear, 1.0),
            ("risk", 0.20, inverted, 1.0),
            ("social", 0.60, linear, 1.0),
        ],
        "search_for_letter": [
            ("pressure", 0.35, linear, 1.0),
            ("opportunity", 1.0, step, 1.0),
            ("confidence", 0.40, linear, 1.0),
        ],
        "finish_paperwork": [
            ("pressure", 1.0 - left, lambda x: quad(x, 2.0), 1.0),
            ("opportunity", 1.0, step, 1.0),
            ("confidence", 0.90, linear, 1.0),
        ],
        "chat_with_nadia": [
            ("pressure", 0.28, linear, 1.0),
            ("opportunity", 1.0, step, 1.0),
            ("confidence", 0.80, linear, 1.0),
            ("social", 0.50, linear, 1.0),
        ],
    }

show("Sami 09:12, letter in the tray", sami_0912())
show("Sami 09:40, letter still in the tray", sami_0940())
show("Sami 09:12, player moved the letter to the shop", sami_after_move())

# ---------- commitment bonus check ----------

def with_commitment(current, challenger, bonus=0.15, threshold=0.10):
    c = current * (1.0 + bonus)
    return c, challenger, c >= challenger * (1.0 + threshold) or challenger <= c

s1 = score(sami_0912()["deliver_letter"])[0]
c2 = score(sami_0912()["chat_with_nadia"])[0]
print(f"\n### commitment check at 09:12: deliver={s1:.4f} chat={c2:.4f}")
print(f"  deliver + 15% = {s1*1.15:.4f}; chat must exceed that by 10% -> needs {s1*1.15*1.10:.4f}")

# ---------- planner: forward A* over a tiny action set ----------

START = {
    "at": "hall_desk", "has_letter": False, "letter_at": "hall_tray",
    "mariam_at": "mariam_flat", "meeting_started": False, "shift_over": False,
}

ACTIONS = [
    # name, cost, preconditions, effects, duration_min
    ("pick_up_letter", 0.5, {"at": "hall_desk", "letter_at": "hall_tray", "has_letter": False},
     {"has_letter": True, "letter_at": "sami"}, 1),
    ("goto_mariam_flat", 2.0, {"has_letter": True}, {"at": "mariam_flat"}, 6),
    ("hand_over_letter", 0.5, {"at": "mariam_flat", "has_letter": True, "mariam_at": "mariam_flat"},
     {"has_letter": False, "letter_at": "mariam", "delivered": True}, 1),
    ("goto_hall_desk", 1.0, {}, {"at": "hall_desk"}, 3),
    ("ask_nadia", 1.0, {"at": "hall_desk", "nadia_at": "hall"}, {"nadia_asked": True}, 2),
    ("file_paperwork", 1.0, {"at": "hall_desk"}, {"paperwork_done": True}, 10),
    ("search_tray", 1.5, {"at": "hall_desk"}, {"tray_searched": True}, 4),
]

GOAL = {"delivered": True}

def matches(state, goal):
    return all(state.get(k) == v for k, v in goal.items())

def heuristic(state, goal):
    return float(sum(1 for k, v in goal.items() if state.get(k) != v))

def applicable(state, action):
    _, _, pre, _, _ = action
    return all(state.get(k) == v for k, v in pre.items())

def apply(state, action):
    _, _, _, eff, _ = action
    s = dict(state)
    s.update(eff)
    return s

def plan(start, goal, max_nodes=200, max_depth=6):
    open_list = [(heuristic(start, goal), 0.0, 0, start, [])]
    seen = set()
    expanded = 0
    while open_list:
        open_list.sort(key=lambda n: (n[0] + n[1], n[2]))
        h, g, depth, state, path = open_list.pop(0)
        expanded += 1
        if expanded > max_nodes:
            return None, expanded
        key = tuple(sorted((k, str(v)) for k, v in state.items()))
        if key in seen:
            continue
        seen.add(key)
        if matches(state, goal):
            return (path, g), expanded
        if depth >= max_depth:
            continue
        for a in ACTIONS:
            if applicable(state, a):
                ns = apply(state, a)
                open_list.append((heuristic(ns, goal), g + a[1], depth + 1, ns, path + [a[0]]))
    return None, expanded

res, expanded = plan(START, GOAL)
print(f"\n### planner: goal {GOAL}")
print(f"  plan={res[0]} cost={res[1]:.1f} nodes_expanded={expanded}")

# after the player moves the letter, Sami's belief is unchanged but the world is not
START2 = dict(START, letter_at="shop_counter")
res2, expanded2 = plan(START2, GOAL)
print(f"  after moving the letter: plan={res2} nodes_expanded={expanded2}")
print("  -> no plan exists; utility layer must fall back to the next goal (F.E.A.R. 'rat' case)")
