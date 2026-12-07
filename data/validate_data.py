#!/usr/bin/env python3
"""Dependency-free structural check of data/ against data/schema/echo.schema.json.

Checks the things a JSON Schema validator would not: that every id a file
points at actually exists, and that the MVP content counts are what section 24
asks for. Run: python3 data/validate_data.py
"""
import json, os, re, sys, glob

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
    # Sorted, so an authored block out of order cannot hide a gap behind its neighbour.
    blocks = sorted(sch["blocks"], key=lambda b: int(b["from"]))
    if int(blocks[0]["from"]) != 0:
        err(f"schedule {sch['resident']}: starts at minute {blocks[0]['from']}, so 0..{blocks[0]['from']} has no block")
    prev_to = 0
    for b in blocks:
        if int(b["from"]) > prev_to:
            err(f"schedule {sch['resident']}: gap {prev_to}..{b['from']} minutes, and the loader returns no block there")
        elif int(b["from"]) < prev_to:
            err(f"schedule {sch['resident']}: block {b['from']}..{b['to']} overlaps the block ending at {prev_to}")
        prev_to = max(prev_to, int(b["to"]))
        if b["space"] not in spaces:
            err(f"schedule {sch['resident']}: block {b['from']}..{b['to']} names space '{b['space']}', "
                f"which is not in spaces.json")
        for n in b.get("needs_served", []):
            if n not in needs: err(f"schedule {sch['resident']}: need {n} unknown")
    # The named pair matters: a schedule that stops at noon is complete in every other
    # respect, so the message has to say which minute it stopped at and which was declared.
    if prev_to != ep["clock_end_t"]:
        err(f"schedule {sch['resident']}: the authored timeline ends at minute {prev_to} but the episode "
            f"declares clock_end_t {ep['clock_end_t']}, so {ep['clock_end_t'] - prev_to} minutes of the "
            f"declared day carry no scheduled work")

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
fam_ids = [f["id"] for f in ep["outcome_families"]]
prec = ep.get("family_precedence") or []
if sorted(prec) != sorted(fam_ids):
    err(f"family_precedence {prec} must list every family exactly once; families are {fam_ids}")
else:
    notes.append("ok  family precedence authored: " + " > ".join(prec))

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
for b in ep.get("beats", []):
    if ("beat.fired", b["id"]) not in text_keys:
        err(f"beat {b['id']}: no beat.fired line in event_text.json, so the timeline would show a blank row")
notes.append(f"ok  event text: {len(texts)} lines, every expectation and every beat has one")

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

# --- the declared day (docs/01 schedule, docs/04 invariant 10) --------
# The coverage rule itself is checked above, beside the rest of the schedule. What is
# left here is the half that compares the authored day to the episode's: the day it is
# written for, and the beats, which are the only authored times the clock can queue.
sched_rows = load("data/world/schedules.json")["payload"]
horizon = int(ep["clock_end_t"])
day = str(ep.get("clock_start", "")).split(" ")[0].lower()
for row in sched_rows:
    if str(row.get("day", "")) != day:
        err(f"schedule {row['resident']}: authored for '{row.get('day')}' but the episode opens on {day}")
beats = ep.get("beats", [])
if not beats:
    err("beats: the episode authors none, so the day has no beats to queue")
else:
    for b in beats:
        if not (0 <= int(b["at_t"]) < horizon):
            err(f"beat {b['id']}: at_t {b['at_t']} is outside the declared day 0..{horizon}")
    last_beat = max(int(b["at_t"]) for b in beats)
    if last_beat < horizon * 3 // 4:
        err(f"beats: the last authored beat is at minute {last_beat} of a {horizon}-minute day, so the last "
            f"{horizon - last_beat} minutes carry no authored beat")
    notes.append(f"ok  declared day: every schedule covers 0..{horizon} minutes with no gap, "
                 f"and the last beat is at {last_beat}")

# --- rules name their beat (docs/01 rule, docs/04 check 8) -----------
# beat_ref is the only machine-readable record of which beat a rule exists for, so it has
# to resolve; and every beat has to be named by some rule, because a beat no rule names is
# a moment in the timeline that nothing reacts at, which is Appendix B applied to the beats.
rule_recs = load("data/world/rules.json")["payload"]
beat_ids = [b["id"] for b in beats]
named = {}
for r in rule_recs:
    ref = r.get("beat_ref")
    if not ref:
        err(f"rule {r['id']}: no beat_ref, so nothing in the data says which beat it exists for")
    elif ref not in beat_ids:
        err(f"rule {r['id']}: beat_ref {ref} is not a beat in the episode ({', '.join(beat_ids)})")
    else:
        named.setdefault(ref, []).append(r["id"])
    early = re.search(r"\bt\s*==\s*-\d+", str(r.get("when", "")))
    if r.get("episode_seed") and not early:
        err(f"rule {r['id']}: marked episode_seed but its when does not fire before the clock starts, "
            f"which is the only thing that exemption is for")
    if early and not r.get("episode_seed"):
        err(f"rule {r['id']}: fires before the clock starts but is not marked episode_seed, so check 8 "
            f"would demand a cause.direct entry for an event that cannot have one")
    if r.get("episode_seed") and r.get("p_permille") != 1000:
        err(f"rule {r['id']}: marked episode_seed with p_permille {r.get('p_permille')}; a seed must be "
            f"certain (1000), because the pre-clock pass has no random stream and a draw before second 0 "
            f"would branch determinism")
for b in beats:
    if b["id"] not in named:
        err(f"beat {b['id']}: no rule names it, so the timeline has a moment nothing reacts at")
notes.append(f"ok  rules: {len(rule_recs)} rules name a beat, and all {len(beat_ids)} beats are named "
             f"by at least one rule")

# --- every event a rule emits has a line (docs/02: the text is written at emission) ---
# The subject is the first field the emit names, which is the rule effect_parser.gd applies:
# `emit object.read {obj: obj_letter, by: rasha}` is keyed on obj_letter, not on the reader.
# A rule whose event has no line renders a blank row in the one place a reader goes to find
# out what happened, and the day would run with fewer visible events than the data has.
emits = 0
for r in rule_recs:
    for op in r.get("then", []):
        m = re.match(r"\s*emit\s+([\w.]+)\s*\{([^}]*)\}", op)
        if not m:
            continue
        emits += 1
        values = [f.split(":")[1].strip() for f in m.group(2).split(",") if ":" in f]
        subject = values[0] if values else ""
        if (m.group(1), subject) not in text_keys:
            err(f"rule {r['id']}: emits {m.group(1)} on {subject}, and event_text.json has no line "
                f"keyed on that pair, so the row would render blank")
notes.append(f"ok  event text: every one of {emits} rule emits has a line keyed on its subject")

# --- pre-clock (docs/02, docs/04 check 15) ---------------------------
# The pre-clock pass is the one step before t=0 at which the engine evaluates rules, and
# the only rules it evaluates there are the episode_seed ones. Both directions are required:
# a seed rule with no pre_clock block has no step to fire at, and a pre_clock block with no
# seed rule is a world nothing runs in. Their times have to be the same number, because a
# block twenty minutes away from the rule it exists for is invisible to a reader.
pre = ep.get("pre_clock")
seed_rules = [r for r in rule_recs if r.get("episode_seed")]
def seed_literal(r):
    m = re.search(r"\bt\s*==\s*(-\d+)", str(r.get("when", "")))
    return int(m.group(1)) if m else None
if pre is None:
    for r in seed_rules:
        err(f"rule {r['id']}: marked episode_seed but the episode authors no pre_clock block, "
            f"so there is no pre-clock step for it to fire at")
else:
    at = pre.get("at_t")
    if not isinstance(at, int) or at >= 0:
        err(f"pre_clock: at_t {at!r} must be negative minutes; the pre-clock step is before the clock starts")
    for rid, sp in (pre.get("spaces") or {}).items():
        if rid not in residents:
            err(f"pre_clock: a space is given for {rid}, who is not a resident")
        if sp not in spaces:
            err(f"pre_clock: {rid} placed in {sp}, which is not in spaces.json")
    for key in (pre.get("state") or {}):
        if not re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+", key):
            err(f"pre_clock: state key {key!r} is not a dotted path such as episode.weather.floor_wet")
        elif not key.startswith("episode."):
            err(f"pre_clock: state key {key!r} is outside state.episode; pre_clock is a second writer "
                f"of the same namespace rule effects write, not a namespace of its own")
    if not seed_rules:
        err("pre_clock: authored but no rule is marked episode_seed, so nothing would run at that second")
    for r in seed_rules:
        lit = seed_literal(r)
        if lit is None:
            err(f"rule {r['id']}: marked episode_seed but its when carries no 't == <negative>' literal, "
                f"so it has no step to fire at")
        elif lit != at:
            err(f"pre_clock: at_t {at} but rule {r['id']} fires at {lit}; the block and the seed rule "
                f"must name the same second")
    notes.append(f"ok  pre-clock: at {at} minutes, {len(seed_rules)} seed rule(s), "
                 f"{len(pre.get('spaces') or {})} resident placed, "
                 f"{len(pre.get('state') or {})} state key(s)")

# --- every name in a rule resolves (docs/01 grammar, docs/04 check 17) -----------------
# A name that resolves to nothing is a rule that fires with a hole in it: a container stored as
# written because no row answers to it, a belief granted to a resident called `asker`, a
# relationship delta on a column no row has. None of those fail at run time, because nothing reads
# the field yet, which is the same shape as a guard term with no producer one layer out. The
# patterns below are the grammar in docs/01 read field by field: `room` in a summary is prose,
# `room` in the resident slot of a rel.delta is a name that has to resolve.
REL_AXES = {"trust_milli", "affection_milli", "resentment_milli", "respect_milli"}
RES_IDS = set(residents)
ref_errors = []

refs_read = [0]
effects_read = [0]

def ref(where, field, value, known, what):
    refs_read[0] += 1
    if value not in known:
        ref_errors.append(f"{where}: {field} '{value}' names no {what}")

def _count_where(text, where, bound=frozenset()):
    # count(<var> in cast where P) >= n: P is a guard, and the names in it have to resolve like
    # any other. Scanned by paren depth rather than a regex, because P may itself call a term
    # that takes brackets (need(r, esteem), has_trait(r, proud)), and a lazy pattern stops at
    # the first ')' and checks a truncated guard as if it were the whole thing. The variable it
    # binds is a resident for the length of P, which is why it is threaded through: a count is the
    # one place a resident has no name of its own.
    at = text.find("count(")
    while at >= 0:
        depth, i = 0, at + len("count")
        while i < len(text):
            if text[i] == "(":
                depth += 1
            elif text[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        inner = text[at + len("count("):i]
        cut = inner.find(" where ")
        if cut >= 0:
            var = inner[:cut].strip().split(" in cast")[0].strip()
            check_guard(inner[cut + len(" where "):], where + " (count where)", bound | {var})
        at = text.find("count(", i)

def _without_counts(text):
    out = text
    at = out.find("count(")
    while at >= 0:
        depth, i = 0, at + len("count")
        while i < len(out):
            if out[i] == "(":
                depth += 1
            elif out[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        out = out[:at] + " " + out[i + 1:]
        at = out.find("count(", at)
    return out

def check_guard(text, where, bound=frozenset()):
    _count_where(text, where, bound)
    # A field after a resident's name is one of five, and anything else is the null-flag defect with
    # a different name: `r.where == 'hall_main'` reads as a space test and is silently false, the way
    # `abdo.was_asked` was silently true. The bound variable of a count is a resident here.
    for m in re.finditer(r"\b(\w+)\.(\w+)", text):
        if (m.group(1) in RES_IDS or m.group(1) in bound) and m.group(2) not in (
                "space", "believes", "belief", "holds", "transition"):
            ref_errors.append(f"{where}: field '{m.group(2)}' on {m.group(1)} is not one the grammar "
                              f"reads (space, believes, belief(), holds, transition)")
    text = _without_counts(text)
    for m in re.finditer(r"(\w+)\.space == (\w+)\.space", text):
        for g in (1, 2): ref(where, "resident", m.group(g), RES_IDS | bound, "resident")
    for m in re.finditer(r"(\w+)\.space == '(\w+)'", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "space", m.group(2), spaces, "space")
    for m in re.finditer(r"(\w+)\.transition (\w+)->(\w+)", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "space", m.group(2), spaces, "space")
        ref(where, "space", m.group(3), spaces, "space")
    for m in re.finditer(r"(\w+)\.believes (\w+)", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "fact", m.group(2), facts, "fact")
    for m in re.finditer(r"(\w+)\.belief\((\w+)\)", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "fact", m.group(2), facts, "fact")
    for m in re.finditer(r"(\w+)\.holds (\w+)", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "object", m.group(2), objects, "object")
    for m in re.finditer(r"object_visible\((\w+), (\w+)\)", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "object", m.group(2), objects, "object")
    for m in re.finditer(r"object_in\((\w+), (\w+)\)", text):
        ref(where, "object", m.group(1), objects, "object")
        if m.group(2) not in objects and m.group(2) not in spaces:
            ref_errors.append(f"{where}: object_in container '{m.group(2)}' names no object and no space")
    for m in re.finditer(r"(\w+) in (\w+)", text):
        if m.group(1) in objects:
            ref(where, "object", m.group(1), objects, "object")
            ref(where, "space", m.group(2), spaces, "space")
    for m in re.finditer(r"has_trait\((\w+), (\w+)\)|modifier\((\w+), (\w+)\)", text):
        who, trait = (m.group(1), m.group(2)) if m.group(1) else (m.group(3), m.group(4))
        ref(where, "resident", who, RES_IDS | bound, "resident")
        ref(where, "trait", trait, traits, "trait")
    for m in re.finditer(r"need\((\w+), (\w+)\)", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "need", m.group(2), needs, "need")
    for m in re.finditer(r"rel\((\w+), (\w+)\)\.(\w+)", text):
        ref(where, "resident", m.group(1), RES_IDS | bound, "resident")
        ref(where, "resident", m.group(2), RES_IDS | bound, "resident")
        ref(where, "relationship axis", m.group(3), REL_AXES, "column in relationships.json")
    for m in re.finditer(r"same_space\((\w+), (\w+)\)", text):
        for g in (1, 2): ref(where, "resident", m.group(g), RES_IDS | bound, "resident")
    for m in re.finditer(r"(\w+)\.locked_by\((\w+)\)", text):
        ref(where, "space", m.group(1), spaces, "space")
        ref(where, "object", m.group(2), objects, "object")

def check_effect(eff, where):
    effects_read[0] += 1
    e = eff.strip()
    m = re.match(r"move (\w+) to (\S+?)(?: \{container: (\w+)\})?$", e)
    if m:
        ref(where, "move object", m.group(1), objects, "object")
        dest = m.group(2)
        if dest.endswith(".inventory"):
            ref(where, "move resident", dest[:-len(".inventory")], RES_IDS, "resident")
        else:
            ref(where, "move space", dest, spaces, "space")
        if m.group(3): ref(where, "move container", m.group(3), objects, "object")
        return True
    m = re.match(r"belief\.(?:gain|revise) (\w+) (\w+)", e)
    if m:
        ref(where, "belief resident", m.group(1), RES_IDS, "resident")
        ref(where, "belief fact", m.group(2), facts, "fact")
        return True
    m = re.match(r"need\.delta (\w+) (\w+)", e)
    if m:
        ref(where, "need.delta resident", m.group(1), RES_IDS, "resident")
        ref(where, "need.delta need", m.group(2), needs, "need")
        return True
    m = re.match(r"rel\.delta (\w+) (\w+) (\w+)", e)
    if m:
        ref(where, "rel.delta from", m.group(1), RES_IDS, "resident")
        ref(where, "rel.delta to", m.group(2), RES_IDS, "resident")
        ref(where, "rel.delta axis", m.group(3), REL_AXES, "column in relationships.json")
        return True
    m = re.match(r"memory\.(?:encode|retrieve) (\w+)", e)
    if m:
        ref(where, "memory resident", m.group(1), RES_IDS, "resident")
        return True
    m = re.match(r"schedule\.nudge (\w+)", e)
    if m:
        ref(where, "schedule.nudge resident", m.group(1), RES_IDS, "resident")
        return True
    m = re.match(r"queue \d+ (\w+)", e)
    if m:
        ref(where, "queued rule", m.group(1), rules, "rule")
        return True
    # The event type is dotted (object.moved, conversation.held), so this is [\w.]+ and not \w+:
    # with \w+ the branch below matched no emit in the file and every emit's names went unread
    # while the summary line still said every name resolved.
    m = re.match(r"emit [\w.]+ \{(.*)\}$", e)
    if m:
        for key, val in re.findall(r"(\w+): ([\w.]+)", m.group(1)):
            if key in ("obj", "object"):
                ref(where, "emit object", val, objects, "object")
            elif key in ("by", "resident"):
                ref(where, "emit " + key, val, RES_IDS, "resident")
            elif key == "target" and val not in residents and val not in objects:
                ref_errors.append(f"{where}: emit target '{val}' names no resident and no object")
            elif key == "to" and val not in spaces and val not in residents and val not in objects:
                ref_errors.append(f"{where}: emit to '{val}' names no space, resident or object")
        return True
    m = re.match(r"state\.episode\.[\w.]+ = (.*)$", e)
    if m:
        rest = m.group(1)
        at = rest.find(" if ")
        if at > 0:
            # The guard is the same term whether or not the line carries an else, and reading it
            # only in the two-branch form left the one-branch form's names unchecked.
            guard = rest[at + 4:]
            if guard.rfind(" else ") >= 0:
                guard = guard[:guard.rfind(" else ")]
            check_guard(guard, where + " (state.if guard)")
        return True
    return False

for _r in rule_recs:
    _where = "rule " + _r["id"]
    check_guard(_r["when"], _where)
    for _eff in _r["then"]:
        if not check_effect(_eff, _where):
            ref_errors.append(f"{_where}: '{_eff}' is an effect no form here reads, so the names in it were not checked")
if ref_errors:
    for _e in ref_errors: err(_e)
else:
    notes.append(f"ok  referents: {refs_read[0]} names in {len(rule_recs)} rules resolve to a row or a "
                 f"vocabulary, across {effects_read[0]} effects")

# --- the outcome layer's names -----------------------------------------------------------
# The outcome predicates are a third grammar and nothing read it, which is how `axis(mariam,
# tarek)` survived: tarek has no resident row and no relationship row, so a family that scored on
# that predicate could never be scored. The forms in use are `belief(r, f)`, `r.held(o)`,
# `axis(a, b)`, the count over the cast with the guard table inside it, and a declared state path.
# A predicate that can never read anything is a family that can never be reached, which is what the
# family precedence work was for.
declared_preds = {p["id"]: p for p in ep["outcome_predicates"]}
declared_paths = set(ep["state_paths"])
rel_pairs = {(row["from"], row["to"]) for row in load("data/world/relationships.json")["payload"]}
outcome_errors = []

def oe(msg):
    outcome_errors.append(msg)

def check_outcome(expr, where):
    # The outcome layer writes the count as a value with the comparison inside it,
    # `count(r in cast where belief(r, f).confidence_milli >= 600)`, which is the scale a count
    # predicate has; the guard grammar writes the same thing as a test with the comparison outside.
    for m in re.finditer(r"count\((\w+) in cast where (.*)\)", expr):
        inner, bound = m.group(2), m.group(1)
        for im in re.finditer(r"belief\((\w+), (\w+)\)", inner):
            if im.group(1) != bound and im.group(1) not in RES_IDS:
                oe(f"{where}: belief subject '{im.group(1)}' names no resident")
            if im.group(2) not in facts:
                oe(f"{where}: fact '{im.group(2)}' names no fact")
        for im in re.finditer(r"\b(\w+)\.(\w+)", inner):
            if (im.group(1) == bound or im.group(1) in RES_IDS) and im.group(2) not in (
                    "space", "believes", "belief", "holds", "transition"):
                oe(f"{where}: field '{im.group(2)}' on {im.group(1)} is not one the grammar reads")
        expr = expr.replace(m.group(0), " ")
    for m in re.finditer(r"belief\((\w+), (\w+)\)", expr):
        if m.group(1) not in RES_IDS:
            oe(f"{where}: belief subject '{m.group(1)}' names no resident")
        if m.group(2) not in facts:
            oe(f"{where}: fact '{m.group(2)}' names no fact")
    for m in re.finditer(r"(\w+)\.believes (\w+)", expr):
        if m.group(1) not in RES_IDS:
            oe(f"{where}: '{m.group(1)}' names no resident")
        if m.group(2) not in facts:
            oe(f"{where}: fact '{m.group(2)}' names no fact")
    for m in re.finditer(r"(\w+)\.held\((\w+)\)", expr):
        if m.group(1) not in RES_IDS:
            oe(f"{where}: '{m.group(1)}' names no resident")
        if m.group(2) not in objects:
            oe(f"{where}: object '{m.group(2)}' names no object")
    for m in re.finditer(r"axis\((\w+), (\w+)\)", expr):
        for g in (1, 2):
            if m.group(g) not in RES_IDS:
                oe(f"{where}: axis end '{m.group(g)}' names no resident, and an axis is a "
                   f"relationship between two of them")
        if (m.group(1), m.group(2)) not in rel_pairs:
            oe(f"{where}: axis({m.group(1)}, {m.group(2)}) names no relationship row")
    for m in re.finditer(r"state\.(episode\.[\w.]+)", expr):
        if m.group(1) not in declared_paths:
            oe(f"{where}: state path '{m.group(1)}' is not declared in state_paths")
    for m in re.finditer(r"\b(\w+)\.(\w+)", expr):
        if m.group(1) in RES_IDS and m.group(2) not in ("believes", "held"):
            oe(f"{where}: field '{m.group(2)}' on {m.group(1)} is not one the outcome grammar "
               f"reads (believes, held())")

for _p in ep["outcome_predicates"]:
    check_outcome(_p["expr"], "outcome predicate " + _p["id"])

referenced = set()
for _fam in ep["outcome_families"]:
    for _m in re.finditer(r"\bop_\w+", _fam["signature"]):
        referenced.add(_m.group(0))
        if _m.group(0) not in declared_preds:
            oe(f"family {_fam['id']}: signature names '{_m.group(0)}', which is not a declared predicate")
for _ob in ep["objectives"]:
    for _score in _ob["scores"]:
        _m = re.match(r"[+-](op_\w+)(?::(\w+))?$", _score.strip())
        if not _m:
            oe(f"objective {_ob['id']}: score '{_score}' is not +op or -op with an optional :value")
            continue
        _pid, _val = _m.group(1), _m.group(2)
        referenced.add(_pid)
        if _pid not in declared_preds:
            oe(f"objective {_ob['id']}: scores '{_pid}', which is not a declared predicate")
        elif _val and _val not in (declared_preds[_pid].get("values") or []):
            oe(f"objective {_ob['id']}: scores {_pid}:{_val}, and {_pid} declares no value '{_val}'")
unscored = [pid for pid in declared_preds if pid not in referenced]
for _e in outcome_errors:
    err(_e)
if not outcome_errors:
    notes.append(f"ok  outcomes: every name in {len(declared_preds)} predicates resolves, every "
                 f"family signature and objective score names a declared predicate, and every "
                 f":value is one the predicate declares")
# Unscored predicates are not a defect: a sub-state axis that varies within a family is worth
# naming and nothing has to score it. They are counted so the set does not grow by accident.
if unscored:
    notes.append(f"note outcomes: {len(unscored)} predicate(s) nothing scores: " + ", ".join(unscored))

# A belief.gain that names a resident who is authored to hold that fact at least as strongly is a
# silent downgrade: nothing states whether gain sets or raises, and under the set reading it writes
# a resident's own knowledge down. Both readings are safe if the line is not there at all.
authored_beliefs = {(b["resident"], b["fact"]): b["confidence_milli"]
                    for b in ep["initial_beliefs"] if b.get("value", True)}
for _r in rule_recs:
    for _eff in _r["then"]:
        _m = re.match(r"belief\.gain (\w+) (\w+) (\d+)", _eff.strip())
        if _m:
            _k = (_m.group(1), _m.group(2))
            if _k in authored_beliefs and authored_beliefs[_k] >= int(_m.group(3)):
                err(f"rule {_r['id']}: belief.gain {_k[0]} {_k[1]} {_m.group(3)} is not stronger than "
                    f"the {authored_beliefs[_k]} that resident is authored to hold")

print("\n".join(notes))
if errors:
    print("\nFAIL")
    for e in errors: print("  -", e)
    sys.exit(1)
print(f"\nPASS: {len(residents)} residents, {len(locations)} locations, {len(objects)} objects, "
      f"{len(facts)} facts, {len(rules)} rules, {len(ep['interventions'])} intervention mechanics")
