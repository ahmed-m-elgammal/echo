#!/usr/bin/env python3
"""Every guard term in the rules has a producer.

A predicate that names a path nothing can write is a rule that can never fire, and the
day runs green without it: the seed the whole chain hangs on tested
`state.weather.floor_wet`, a field no file in the repository produces, and the run fired
all ten beats and closed its horizon anyway. A guard is only worth what writes it, so
this scans every rule's `when` terms against the effects docs/01 allows.

Three properties, all from docs/01 and docs/02:

  * an effect can write `state.episode.<path>` and nothing else under `state.`, so a
    `state.episode.<path>` test needs a `then` op that sets it, because a flag no rule
    sets is a guard no rule can satisfy;
  * the episode's `pre_clock.state` is the other producer: it authors any dotted path into
    world state before the first tick, which is what lets the seed read
    `episode.weather.floor_wet`;
  * a `state.<group>...` test that neither a rule nor `pre_clock` produces has no producer
    at all, and the rule can never fire.

Exit status is 1 when either fails. A term that is waiting on content somebody still has
to author goes in PENDING with the reason and the owner; an entry that is no longer
needed fails the build, so the list cannot rot.
"""
import glob
import json
import re
import sys

RULES = "data/world/rules.json"
EPISODES = "data/episodes/*.json"

# Terms that are known to be unproduced today, each with the commit that should delete it.
# Empty on purpose. rule_loss_becomes_public now sets letter_missing_public, so the entry
# that used to wait here is gone; an entry that is no longer needed fails the build, which
# is what keeps this list from becoming a list of excuses.
PENDING = {}

errors = []
pending_seen = set()

payload = json.load(open(RULES))["payload"]
written = set()
for rule in payload:
    for op in rule.get("then", []):
        m = re.match(r"\s*state\.episode\.([A-Za-z0-9_.]+)\s*=", op)
        if m:
            written.add("episode." + m.group(1))

authored = set()
for path in sorted(glob.glob(EPISODES)):
    pre = (json.load(open(path)).get("payload") or {}).get("pre_clock") or {}
    authored.update((pre.get("state") or {}).keys())

def classify(rule_id, path, written, authored):
    """What is wrong with one state term. Every producer writes a full state path: a rule's
    then op setting state.episode.X writes "episode.X", and a pre_clock.state key is applied
    as-is, so it writes whatever path it spells. The guard is satisfied only by its own
    spelling, because two spellings are two paths and one of them is a guard nothing writes.
    """
    if path in written or path in authored:
        return []
    if path.startswith("episode.") and path[len("episode."):] in PENDING:
        return ["PENDING"]
    if path.startswith("episode."):
        return ["%s: guard tests state.%s, and neither a rule's then nor any episode's "
                "pre_clock.state writes that path, so the guard can never be true"
                % (rule_id, path)]
    return ["%s: guard tests state.%s, and no episode's pre_clock.state writes that path, "
            "so nothing can ever produce it" % (rule_id, path)]


def self_test():
    """The check proves it can fail before it judges the content, because a validator that
    has never been seen to reject anything is a validator nobody should trust."""
    cases = [
        ("episode.foo", {"episode.foo"}, set(), True),
        ("episode.foo", set(), {"episode.foo"}, True),
        ("weather.floor_wet", set(), set(), False),
        ("episode.foo", set(), {"foo"}, False),
        ("foo", {"episode.foo"}, set(), False),
    ]
    bad = []
    for path, written, authored, wanted in cases:
        got = not classify("t", path, written, authored)
        if got != wanted:
            bad.append("self-test: state.%s with written=%s authored=%s classified %s"
                       % (path, sorted(written), sorted(authored), "produced" if got else "dead"))
    return bad


for line in self_test():
    errors.append(line)

for rule in payload:
    when = str(rule.get("when", ""))
    for path in sorted(set(re.findall(r"state\.([A-Za-z0-9_.]+)", when))):
        for verdict in classify(rule["id"], path, written, authored):
            if verdict == "PENDING":
                pending_seen.add(path[len("episode."):])
            else:
                errors.append(verdict)

for flag in PENDING:
    if flag not in pending_seen:
        errors.append("PENDING entry %s is no longer needed; delete it from "
                      "validate_guards.py" % flag)

# --- what a guard may read about a person ----------------------------
# A resident has beliefs, a space, objects they hold, transitions, traits and needs. Anything
# else a guard wants to know is a flag under state.episode, because no effect can write a
# resident attribute: five guards once read abdo.was_asked and the like, and nothing could
# ever set them, so most of the back half of the day was unreachable with every check green.
READABLE = {"believes", "space", "holds", "transition"}
residents = {r["id"]: r for r in json.load(open("data/world/residents.json"))["payload"]}
traits = {t["id"] for t in json.load(open("data/world/traits.json"))["payload"]}
needs = {n["id"] for n in json.load(open("data/world/needs.json"))["payload"]}
readable = READABLE | traits | needs

def negated(text, start, end):
    """True when the term at [start:end] is read as absent: `not X` or `X == false`."""
    if re.search(r"\bnot\s+$", text[:start]):
        return True
    return bool(re.match(r"\s*==\s*false\b", text[end:]))

def state_reads(when):
    return [(m.group(1), negated(when, m.start(), m.end()))
            for m in re.finditer(r"state\.([A-Za-z0-9_.]+)", when)]

def belief_reads(when):
    return [(m.group(1), m.group(2), negated(when, m.start(), m.end()))
            for m in re.finditer(r"(\w+)\.believes\s+(\w+)", when)]

for rule in payload:
    when = str(rule.get("when", ""))
    for m in re.finditer(r"(\w+)\.(\w+)", when):
        who, attr = m.group(1), m.group(2)
        if who in residents and attr not in readable:
            errors.append("%s: guard reads %s.%s, and no effect can write a resident "
                          "attribute; flags live under state.episode (docs/01)"
                          % (rule["id"], who, attr))

# --- a positive belief read needs a producer -------------------------
initial = set()      # (resident, fact) held at t=0
granted = set()      # (resident, fact) a rule grants
broadcast = set()    # facts granted to the room
predicates = []      # outcome predicate and objective expressions, for the reader check
episode = None
for path in sorted(glob.glob(EPISODES)):
    ep = json.load(open(path)).get("payload") or {}
    if "beats" not in ep:
        continue     # the event network sits beside the episode and has no payload
    episode = ep
    for b in ep.get("initial_beliefs") or []:
        initial.add((b["resident"], b["fact"]))
    for p in ep.get("outcome_predicates") or []:
        predicates.append(str(p.get("expr", "")))
    for o in ep.get("objectives") or []:
        predicates.extend(str(s) for s in o.get("scores") or [])
for rule in payload:
    for op in rule.get("then", []):
        m = re.match(r"\s*belief\.(?:gain|revise)\s+(\w+)\s+(\w+)", op)
        if m:
            if m.group(1) == "room":
                broadcast.add(m.group(2))
            else:
                granted.add((m.group(1), m.group(2)))
for rule in payload:
    for who, fact, neg in belief_reads(str(rule.get("when", ""))):
        if neg:
            continue
        if (who, fact) in initial or (who, fact) in granted or fact in broadcast:
            continue
        errors.append("%s: guard needs %s.believes %s, and nothing grants it: not an initial "
                      "belief, no belief.gain for that resident, no broadcast to the room"
                      % (rule["id"], who, fact))

# --- a written flag needs a reader -----------------------------------
readers = set()
for rule in payload:
    for path, _ in state_reads(str(rule.get("when", ""))):
        readers.add(path)
for expr in predicates:
    for m in re.finditer(r"state\.([A-Za-z0-9_.]+)", expr):
        readers.add(m.group(1))
for path in sorted(written):
    if path not in readers:
        errors.append("state.%s is written by a rule and read by nothing: no guard, no outcome "
                      "predicate and no objective mentions it" % path)

# --- what can fire from the authored start ---------------------------
# The producer checks say a guard's terms could be true; this says whether the day can put
# them together, and the schedule half of it says whether anyone is in the room.
known_facts = set(initial)
known_flags = set(authored)
fireable = []
changed = True
while changed:
    changed = False
    for rule in payload:
        if rule["id"] in fireable:
            continue
        when = str(rule.get("when", ""))
        ok = all((w, f) in known_facts or f in broadcast for w, f, neg in belief_reads(when) if not neg)
        if ok:
            ok = all(p in known_flags for p, neg in state_reads(when) if not neg)
        if not ok:
            continue
        fireable.append(rule["id"])
        for op in rule.get("then", []):
            m = re.match(r"\s*state\.episode\.([A-Za-z0-9_.]+)\s*=", op)
            if m:
                known_flags.add("episode." + m.group(1))
            m = re.match(r"\s*belief\.(?:gain|revise)\s+(\w+)\s+(\w+)", op)
            if m:
                if m.group(1) == "room":
                    broadcast.add(m.group(2))
                else:
                    known_facts.add((m.group(1), m.group(2)))
        changed = True

blocks = {row["resident"]: row["blocks"]
          for row in json.load(open("data/world/schedules.json"))["payload"]}
private = {s["id"] for s in json.load(open("data/world/spaces.json"))["payload"] if s.get("private")}
horizon = int((episode or {}).get("clock_end_t", 840))
pre_clock = (episode or {}).get("pre_clock") or {}

def space_at(resident, minute):
    # at the pre-clock tick the world is the one the episode authored, not the schedule's
    if pre_clock and minute == int(pre_clock.get("at_t", 0)):
        placed = pre_clock.get("spaces") or {}
        if resident in placed:
            return placed[resident]
    for b in blocks.get(resident, []):
        if b["from"] <= minute < b["to"]:
            return b["space"]
    return None

def window(rule):
    # only the seed rule may fire before the clock starts, so only it gets that minute in its
    # window; an ordinary rule's day begins at 0 even though the pre-clock tick exists.
    when = str(rule.get("when", ""))
    lo = int(pre_clock.get("at_t", 0)) if rule.get("episode_seed") else 0
    hi = horizon - 1
    for m in re.finditer(r"\bt\s*(==|>=|>|<=|<)\s*(-?\d+)", when):
        op, n = m.group(1), int(m.group(2))
        if op == "==": lo, hi = max(lo, n), min(hi, n)
        elif op == ">=": lo = max(lo, n)
        elif op == ">": lo = max(lo, n + 1)
        elif op == "<=": hi = min(hi, n)
        elif op == "<": hi = min(hi, n - 1)
    return range(lo, hi + 1)

def presence_ok(rule):
    """True when one minute in the guard's window satisfies every presence term at once."""
    when = str(rule.get("when", ""))
    minutes = list(window(rule))
    if not minutes:
        return False, "its time window is empty"
    checks = []
    for m in re.finditer(r"(\w+)\.space\s*==\s*'(\w+)'", when):
        who, want = m.group(1), m.group(2)
        checks.append((lambda t, who=who, want=want: space_at(who, t) == want,
                       "%s is never in %s" % (who, want)))
    for m in re.finditer(r"(\w+)\.space\s*==\s*(\w+)\.space", when):
        a, b = m.group(1), m.group(2)
        checks.append((lambda t, a=a, b=b: space_at(a, t) is not None and space_at(a, t) == space_at(b, t),
                       "%s and %s are never in the same space" % (a, b)))
    for m in re.finditer(r"(\w+)\.space\.private", when):
        who = m.group(1)
        checks.append((lambda t, who=who: space_at(who, t) in private,
                       "%s is never in a private space" % who))
    for m in re.finditer(r"(\w+)\.transition\s+(\w+)->(\w+)", when):
        who, a, b = m.group(1), m.group(2), m.group(3)
        checks.append((lambda t, who=who, a=a, b=b: space_at(who, t) == a and space_at(who, t + 1) == b,
                       "%s never moves %s to %s" % (who, a, b)))
    for pred, why in checks:
        minutes = [t for t in minutes if pred(t)]
        if not minutes:
            return False, why + " during its window"
    return True, ""

unaided, need_player = [], []
for rule in payload:
    if rule["id"] not in fireable:
        continue
    ok, why = presence_ok(rule)
    (unaided if ok else need_player).append(rule["id"])
dead = [r["id"] for r in payload if r["id"] not in fireable]

for line in errors:
    print("guard: " + line, file=sys.stderr)
if errors:
    print("FAIL: %d guard term(s) with no producer" % len(errors), file=sys.stderr)
    sys.exit(1)
print("guards: %d rules, every state term has a producer (%d pending)" % (len(payload), len(pending_seen)))
print("reach: %d of %d rules fire unaided from the authored start, %d more need the player, %d dead"
      % (len(unaided), len(payload), len(need_player), len(dead)))
for rid in need_player:
    rule = [r for r in payload if r["id"] == rid][0]
    print("  player: %s (%s)" % (rid, presence_ok(rule)[1]))
