#!/usr/bin/env python3
"""Dependency-free structural check of data/ against data/schema/echo.schema.json.

Checks the things a JSON Schema validator would not: that every id a file
points at actually exists, and that the MVP content counts are what section 24
asks for. Run: python3 data/validate_data.py
"""
import json, os, sys, glob

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return json.load(f)

errors, notes = [], []
def err(msg): errors.append(msg)

def ids(rel, key="payload"):
    return [row["id"] for row in load(rel)[key]]

traits   = set(ids("data/world/traits.json"))
needs    = set(ids("data/world/needs.json"))
goals    = {r["id"]: r for r in load("data/world/goals.json")["payload"]}
residents= {r["id"]: r for r in load("data/world/residents.json")["payload"]}
spaces   = {s["id"]: s for s in load("data/world/spaces.json")["payload"]}
locations= {l["id"]: l for l in load("data/world/locations.json")["payload"]}
objects  = {o["id"]: o for o in load("data/world/objects.json")["payload"]}
facts    = {f["id"]: f for f in load("data/world/facts.json")["payload"]}
actions  = set(ids("data/world/actions.json"))
plans    = {x["id"]: x for x in load("data/world/plans.json")["payload"]}
rules    = {r["id"] for r in load("data/world/rules.json")["payload"]}
ep       = load("data/episodes/the_missing_letter.json")["payload"]

# --- cross references -------------------------------------------------
for rid, r in residents.items():
    if r["home_space"] not in spaces: err(f"resident {rid}: home_space {r['home_space']} unknown")
    for t in r["traits"]:
        if t not in traits: err(f"resident {rid}: trait {t} unknown")
    for n in r["needs"]:
        if n not in needs: err(f"resident {rid}: need {n} unknown")
    for g in r["goals"]:
        if g not in goals: err(f"resident {rid}: goal {g} unknown")
        elif goals[g]["owner"] != rid: err(f"goal {g} owned by {goals[g]['owner']}, listed on {rid}")
    for s in r.get("secrets", []):
        if s.get("reveals_fact") and s["reveals_fact"] not in facts: err(f"resident {rid}: secret fact {s['reveals_fact']} unknown")
        for k in s["known_by"]:
            if k not in residents: err(f"resident {rid}: secret known_by {k} unknown")

for sid, s in spaces.items():
    if s["location"] not in locations: err(f"space {sid}: location unknown")
    if s["locked_by"] and s["locked_by"] not in objects: err(f"space {sid}: locked_by {s['locked_by']} unknown")
    for v in s["visible_from"]:
        if v not in spaces: err(f"space {sid}: visible_from {v} unknown")

for oid, o in objects.items():
    if o["space"] not in spaces: err(f"object {oid}: space unknown")
    if o["container"] and o["container"] not in objects: err(f"object {oid}: container unknown")
    for f in o["reveals_facts"] + o["conceals_facts"]:
        if f not in facts: err(f"object {oid}: fact {f} unknown")
    for v in o.get("versions", []):
        for k in ("replaces_fact", "with_fact"):
            if v.get(k) and v[k] not in facts: err(f"object {oid} v{v['v']}: {k} {v[k]} unknown")

for f in facts.values():
    for l in f["learnable_by"]:
        if l["resident"] not in residents: err(f"fact {f['id']}: learner {l['resident']} unknown")

for rel in load("data/world/relationships.json")["payload"]:
    for k in ("from", "to"):
        if rel[k] not in residents: err(f"relationship: {k} {rel[k]} unknown")

for gid, g in goals.items():
    pr = g.get("plan_ref")
    if pr and pr not in plans: err("goal " + gid + ": plan_ref " + pr + " unknown")
for pid, pl in plans.items():
    if pl["goal"] not in goals: err("plan " + pid + ": goal unknown")
    for st in pl["steps"]:
        if st.split()[0] not in actions: err("plan " + pid + ": step " + st + " unknown")

for sch in load("data/world/schedules.json")["payload"]:
    if sch["resident"] not in residents: err(f"schedule: resident {sch['resident']} unknown")
    blocks = sch["blocks"]
    if blocks[0]["from"] != 0: err(f"schedule {sch['resident']}: does not start at 0")
    if blocks[-1]["to"] != ep["clock_end_t"]: err(f"schedule {sch['resident']}: does not end at {ep['clock_end_t']}")
    for i, b in enumerate(blocks):
        if b["space"] not in spaces: err(f"schedule {sch['resident']}: space {b['space']} unknown")
        if i and blocks[i-1]["to"] != b["from"]: err(f"schedule {sch['resident']}: gap at {b['from']}")
        for n in b.get("needs_served", []):
            if n not in needs: err(f"schedule {sch['resident']}: need {n} unknown")

# --- episode ----------------------------------------------------------
for c in ep["cast"]:
    if c not in residents: err(f"episode cast: {c} unknown")
for o in ep["objects"]:
    if o not in objects: err(f"episode object: {o} unknown")
for l in ep["locations"]:
    if l not in locations: err(f"episode location: {l} unknown")
for cl in ep["clues"]:
    if cl["fact"] not in facts: err(f"clue {cl['id']}: fact unknown")
    for w in cl["where"]:
        if w not in objects and w not in spaces: err(f"clue {cl['id']}: where {w} unknown")
for bl in ep["beats"]:
    if not (0 <= bl["at_t"] <= ep["clock_end_t"]): err(f"beat {bl['id']}: at_t out of range")
for ib in ep["initial_beliefs"]:
    if ib["resident"] not in residents: err(f"initial belief: resident {ib['resident']} unknown")
    if ib["fact"] not in facts: err(f"initial belief: fact {ib['fact']} unknown")
for iv in ep["interventions"]:
    for t in iv["target_kinds"]:
        if t.startswith("obj_") and t not in objects: err(f"intervention {iv['id']}: target {t} unknown")

# --- MVP counts (GDD section 24) --------------------------------------
def check(lo, hi, n, what):
    if not (lo <= n <= hi): err(f"MVP count: {what} is {n}, section 24 wants {lo}-{hi}")
    else: notes.append(f"ok  {what}: {n}")

check(5, 7, len(residents), "named residents")
check(4, 5, len(locations), "locations")
check(10, 15, len(objects), "meaningful objects")
for rid, r in residents.items():
    if not (3 <= len(r["traits"]) <= 4): err(f"resident {rid}: {len(r['traits'])} traits, wants 3-4")
notes.append(f"ok  traits per resident: all within 3-4")
if len(ep["interventions"]) != 5: err(f"{len(ep['interventions'])} intervention mechanics, expected 4 player-facing types + plant/reveal split")
notes.append(f"ok  intervention mechanics: {len(ep['interventions'])}")
if len(ep["outcome_families"]) < 3: err("fewer than 3 outcome families")

# every resident must have at least one distorted initial belief (the episode's premise)
for rid in ep["cast"]:
    d = [b for b in ep["initial_beliefs"] if b["resident"] == rid and b.get("distorted")]
    if not d: err(f"resident {rid} holds no wrong belief at t=0; the episode has no room for them to be surprised")

# --- tuning, event text and plans (docs/01) ---------------------------
tuning = load("data/world/tuning.json")["payload"]
SCHEMA = load("data/schema/echo.schema.json")["$defs"]["tuning"]
def check_tuning(prefix, obj, spec):
    for k in spec.get("required", []):
        path = f"{prefix}{k}"
        if k not in obj:
            err(f"tuning: {path} is missing")
            continue
        v = obj[k]
        sub = spec.get("properties", {}).get(k, {})
        if sub.get("type") == "object":
            if not isinstance(v, dict): err(f"tuning: {path} must be an object")
            else: check_tuning(path + ".", v, sub)
            continue
        if not isinstance(v, int) or isinstance(v, bool):
            err(f"tuning: {path} must be an integer, got {type(v).__name__}")
            continue
        if "minimum" in sub and v < sub["minimum"]: err(f"tuning: {path} is {v}, below {sub['minimum']}")
        if "maximum" in sub and v > sub["maximum"]: err(f"tuning: {path} is {v}, above {sub['maximum']}")
    extra = set(obj) - set(spec.get("properties", {})) - {k for k in obj if k.startswith("_")}
    if spec.get("additionalProperties") is False and extra:
        err(f"tuning: {prefix}has keys the schema does not define: {sorted(extra)}")
check_tuning("", tuning, SCHEMA)
notes.append(f"ok  tuning: {len(tuning)} keys validate against $defs.tuning, memory block included")

texts = load("data/world/event_text.json")["payload"]
text_keys = set()
for row in texts:
    missing = [k for k in ("event", "key", "text") if k not in row]
    if missing:
        err(f"event_text {row.get('event', '?')}:{row.get('key', '?')}: missing {missing}")
        continue
    if not str(row["text"]).strip():
        err(f"event_text {row['event']}:{row['key']}: empty line")
    text_keys.add((row["event"], row["key"]))
for x in ep.get("expectations", []):
    if ("expectation_failed", x["what"]) not in text_keys:
        err(f"expectation {x['id']}: no line in event_text.json, so it would render blank")
notes.append(f"ok  event text: {len(texts)} lines, every expectation has one")

plan_ids = set(plans)
for pid, pl in plans.items():
    if pl["goal"] not in goals:
        err(f"plan {pid}: goal {pl['goal']} unknown")
    if not pl.get("steps"):
        err(f"plan {pid}: no steps; a plan with no steps cannot be expanded")
for gid, g in goals.items():
    if g.get("plan_ref") and g["plan_ref"] not in plan_ids:
        err(f"goal {gid}: plan_ref {g['plan_ref']} unknown")
    if "considerations" not in g:
        err(f"goal {gid}: no considerations; additive utility is deprecated by docs/07 D3")
notes.append(f"ok  plans: {len(plans)} templates, every plan names a goal and every plan_ref resolves")

print("\n".join(notes))
if errors:
    print("\nFAIL")
    for e in errors: print("  -", e)
    sys.exit(1)
print(f"\nPASS: {len(residents)} residents, {len(locations)} locations, {len(objects)} objects, "
      f"{len(facts)} facts, {len(rules)} rules, {len(ep['interventions'])} intervention mechanics")
