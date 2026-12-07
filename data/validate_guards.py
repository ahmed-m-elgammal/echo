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

Four more properties came out of the same night's findings. Each is mechanical and each
reports a count, because a zero is an answer worth hearing:

  * vocabulary: a trait or need a guard reads must exist in the vocabulary and have a value on
    that resident, or the term is false forever;
  * presence: a guard with a space or move term needs a minute in its window at which the
    schedule has everyone there, all at once;
  * reach: for every rule, the earliest tick at which every term can hold, propagated from the
    initial beliefs and the pre_clock state through the rules that grant and set things. This
    is a satisfiability claim, not a run: it says a tick exists, not that the reference day
    reaches it. The day-run count is the reachability suite's to print, and it is the number
    to hold a rule to;
  * constant terms: a guard term whose value no rule moves reads as conditional and is not. Three
    buckets, because they are three different findings: constant by design (the wet floor, what
    Sami knows at 07:00), constant unless the player acts (the only route to it is an
    intervention, which is the whole shape of the game), and dead (a meter nothing can move);
  * outcome declaration: a flag the outcome layer reads is written by a rule and read by no
    rule, which is exactly what an orphan looks like. The episode's `outcome_state` names
    those paths and the check runs both ways, so an undeclared orphan still fails and a
    declaration nothing writes fails too.

What this file is, and what it is not. Every check here reads the guard text with a regular
expression, which makes it a pre-parse lint: it catches a malformed file before the parser ever
sees it, and it is not the authority on what a term means. Two readings of the same text
disagreeing is how four guards read a need id in attribute position for a week, passed every
check in this file, and compiled to a trait test on an attribute no resident has. The authority
is the parser's own output: `tests/dump_guards.gd` emits every rule's parsed terms, rule
by rule and term by term, with kind and fields, and this file reads that dump when it is there.
Until it is, each text check below under-counts silently when a term is written in a form it does
not recognise, and reach is the loudest case: it evaluates time, belief, flag, space and
transition terms and assumes every other term true, so its count says nothing about a need, a
trait, a relationship, a held object or a visibility test.

Exit status is 1 when any of them fails. A term that is waiting on content somebody still has
to author goes in PENDING with the reason and the owner; an entry that is no longer needed
fails the build, so the list cannot rot.
"""
import glob
import json
import os
import re
import sys

DUMP = os.environ.get("CONTRACT_DUMP", "build/guards.json")
# A missing dump has two readers with opposite needs. In CI the parse is the authority, so its
# absence is an error: a green run without it is a claim nobody checked. Locally it is a warning,
# because a developer without a Godot build should still get the lint's answer.
REQUIRE_DUMP = ("--require-dump" in sys.argv
                or os.environ.get("CI", "").strip().lower() in ("1", "true", "yes"))
# The kinds the parser can build, read out of the parser's own source so the list cannot drift
# from the thing that produces them. A kind in a dump that is not here means the dump came from a
# different parser than the one in the tree: stale, or edited by hand, and either way not a parse.
GUARD_PARSER = "sim/rules/guard_parser.gd"

def parser_kinds():
    try:
        src = open(GUARD_PARSER, encoding="utf-8").read()
    except OSError:
        return None
    found = set(re.findall(r'"kind":\s*"([a-z_]+)"', src))
    return found or None

SATISFIABLE = parser_kinds() or {
    "time", "flag", "space", "same_space", "space_private", "transition", "believes",
    "belief_confidence", "trait", "need", "rel", "holds", "object_in", "object_in_space",
    "object_visible", "space_locked_by", "count", "not",
}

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

# --- the parse is the authority -------------------------------------------
def dump_term_kinds(term, out):
    """Every kind in a term, including the one nested under `not`."""
    if not isinstance(term, dict):
        return out
    out.append(term.get("kind"))
    inner = term.get("term")
    if isinstance(inner, dict):
        dump_term_kinds(inner, out)
    return out

rule_ids = {r["id"] for r in payload}
parsed_terms = {}
dump_terms = []
if os.path.exists(DUMP):
    dump = json.load(open(DUMP))
    terms = dump.get("terms") or []
    dump_terms = terms
    for problem in dump.get("problems") or []:
        errors.append("parse: %s" % problem)
    if isinstance(dump.get("rules"), int) and dump["rules"] != len(payload):
        errors.append("parse: the dump covers %d rules and the rules file has %d, so the dump is "
                      "stale" % (dump["rules"], len(payload)))
    for term in terms:
        parsed_terms.setdefault(term.get("rule"), []).append(term)
    for rid in sorted(rule_ids):
        if rid not in parsed_terms:
            errors.append("parse: %s has no term in the dump, so either its guard parses to "
                          "nothing or the dump is stale" % rid)
    for rid in parsed_terms:
        if rid not in rule_ids:
            errors.append("parse: %s is in the dump and not in the rules file" % rid)
    for term in terms:
        for kind in dump_term_kinds(term, []):
            if kind not in SATISFIABLE:
                errors.append("parse: %s: term %r has kind %r, which the parser in %s cannot "
                              "build, so the dump is stale or was edited"
                              % (term.get("rule"), term.get("text", ""), kind, GUARD_PARSER))
    parse_line = ("parse: %d rules and %d terms read from %s, as the parser built them (%d kinds)"
                  % (dump.get("rules", 0), len(terms), DUMP, len(dump.get("kinds") or [])))
else:
    if REQUIRE_DUMP:
        errors.append("parse: no contract dump at %s and this run requires one (%s); the parse is "
                      "the authority on what a term is and its absence is not a pass"
                      % (DUMP, "CI" if os.environ.get("CI") else "--require-dump"))
    parse_line = ("parse: no contract dump at %s, so every check below reads the guard text and "
                  "can miss a term the parser refuses (docs/04, the content dump)%s"
                  % (DUMP, "" if REQUIRE_DUMP else "; a local run, so this is a warning"))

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

# --- a guard may only read what a person is, and that vocabulary exists ---
# Five guards once read resident attributes nothing can write, and one read a trait that is
# not in the vocabulary at all. Both are the same defect: a guard term that no part of the
# content could ever make true. This section names the vocabulary and refuses anything
# outside it, including a real trait that this particular resident does not have.
READABLE = {"believes", "space", "holds", "transition"}
residents = {r["id"]: r for r in json.load(open("data/world/residents.json"))["payload"]}
traits = {t["id"] for t in json.load(open("data/world/traits.json"))["payload"]}
needs = {n["id"] for n in json.load(open("data/world/needs.json"))["payload"]}

vocabulary = []
for rule in payload:
    when = str(rule.get("when", ""))
    for m in re.finditer(r"(\w+)\.(\w+)", when):
        who, attr = m.group(1), m.group(2)
        if who not in residents or attr in READABLE:
            continue
        # `who.attribute <op> n` is gone: no store holds a number for a trait id, so the form
        # meant one thing to the parser and another to everyone reading the sentence. Membership
        # and numbers have their own forms now, and this refuses the old one by name.
        vocabulary.append(
            "%s: guard reads %s.%s, and that form is gone. Use has_trait(%s, %s) for membership, "
            "modifier(%s, %s) <op> n for a number from traits.json, or need(%s, %s) <op> n for a "
            "need" % (rule["id"], who, attr, who, attr, who, attr, who, attr))
errors.extend(vocabulary)

# --- a need term can reach the number it asks for -------------------------
# The reach model below evaluates time, belief, flag, space and transition terms and assumes
# every other term true, so a need test is exactly the kind of term it cannot vouch for. This
# closes the four the episode has: the authored value, plus the deltas the day can apply, has to
# be able to cross the threshold, or the term is false for every seed.
need_deltas = {}
for rule in payload:
    for op in rule.get("then", []):
        m = re.match(r"\s*need\.delta\s+(\w+)\s+(\w+)\s+(-?\d+)", str(op))
        if m:
            need_deltas.setdefault((m.group(1), m.group(2)), []).append(int(m.group(3)))

need_clock = {n["id"]: int(n.get("decay_per_hour_milli") or 0)
              for n in json.load(open("data/world/needs.json"))["payload"]}

need_terms = [t for t in dump_terms if t.get("kind") == "need"]
unreachable_needs = []
for t in need_terms:
    who, need, op, value = t.get("who"), t.get("need"), t.get("op"), t.get("value")
    if who not in residents or need not in (residents[who].get("needs") or {}):
        continue                      # the vocabulary check already names this one
    base = residents[who]["needs"][need]
    ds = need_deltas.get((who, need), [])
    lo = base + sum(d for d in ds if d < 0)
    hi = base + sum(d for d in ds if d > 0)
    can = {"<": lo < value, "<=": lo <= value, ">": hi > value, ">=": hi >= value,
           "==": lo <= value <= hi}.get(op, True)
    if not can:
        unreachable_needs.append(
            "%s: %s.%s can never be %s %d, and the day can move it only between %d and %d"
            % (t.get("rule"), who, need, op, value, lo, hi))
errors.extend(unreachable_needs)

# --- a term that cannot change reads as conditional and is not -------------
# A guard whose term tests a value nothing in the day moves answers the same at 07:00 and at
# 22:00: it makes the rule look more conditional than it is, and a sweep then measures a day where
# that clause is a constant. Reported as a count and a list, not an error, because an authored
# constant is a legitimate reading until someone decides it should be a cause. This is also why
# there is no separate "a need nothing moves" line: a need the day never moves is a constant term
# like any other, and one fact gets one reading.
pre_placed = {}
for path in sorted(glob.glob(EPISODES)):
    doc = json.load(open(path))
    if "payload" not in doc:
        continue
    block_ = (doc["payload"].get("pre_clock") or {}).get("spaces") or {}
    pre_placed.update(block_)
sched_spaces = {}
for row in json.load(open("data/world/schedules.json"))["payload"]:
    spaces = {b["space"] for b in row.get("blocks") or []}
    if row["resident"] in pre_placed:
        spaces.add(pre_placed[row["resident"]])
    sched_spaces[row["resident"]] = spaces

moved_objects, granted_beliefs, rel_moves = set(), set(), set()
for rule in payload:
    for op in rule.get("then", []):
        text = str(op)
        m = re.match(r"\s*move\s+(\w+)\s+to\s+", text)
        if m:
            moved_objects.add(m.group(1))
        m = re.match(r"\s*belief\.(?:gain|revise)\s+(\w+)\s+(\w+)", text)
        if m:
            granted_beliefs.add((m.group(1), m.group(2)))
        m = re.match(r"\s*rel\.delta\s+(\w+)\s+(\w+)\s+(\w+)", text)
        if m:
            rel_moves.add((m.group(1), m.group(2), m.group(3)))

def term_can_change(term):
    """True when the day can move the value this term tests."""
    kind = term.get("kind")
    if kind == "not":
        return term_can_change(term.get("term") or {})
    if kind in ("time", "transition"):
        return True
    if kind == "flag":
        return ("episode." + str(term.get("path"))) in written
    if kind in ("believes", "belief_confidence"):
        return (term.get("who"), term.get("fact")) in granted_beliefs
    if kind == "need":
        return bool(need_deltas.get((term.get("who"), term.get("need")))) \
            or need_clock.get(term.get("need"), 0) > 0
    if kind == "rel":
        return (term.get("a"), term.get("b"), term.get("field")) in rel_moves
    if kind == "space":
        return len(sched_spaces.get(term.get("who"), set())) > 1
    if kind == "same_space":
        return len(sched_spaces.get(term.get("who"), set())) > 1 \
            or len(sched_spaces.get(term.get("other"), set())) > 1
    if kind in ("holds", "object_in", "object_in_space"):
        return str(term.get("object")) in moved_objects
    if kind == "object_visible":
        return str(term.get("object")) in moved_objects \
            or (term.get("who") is not None and len(sched_spaces.get(term.get("who"), set())) > 1)
    return True     # a kind this walk does not model is assumed able to change

def constant_bucket(term):
    """Why a constant term is constant, and whether that is a defect.

    A meter nothing can move is dead: it reads as a live number and is a fact about the cast. A
    fact nothing in the day moves is a design choice when the player could still move it, and a
    fact about the world when nobody could. The middle case is the whole shape of the game: the
    player's job is to make true what the day will not.
    """
    kind = term.get("kind")
    if kind == "not":
        return constant_bucket(term.get("term") or {})
    if kind in ("need", "rel"):
        return "dead"
    if kind in ("believes", "belief_confidence"):
        # "someone does not know this" is the shape only the player can change: no rule grants
        # it, and an intervention is what would.
        return "player" if term.get("value") is False else "by design"
    if kind == "flag":
        return "by design"
    return "player"

constant_buckets = {"by design": [], "player": [], "dead": []}
for t in dump_terms:
    if term_can_change(t):
        continue
    constant_buckets[constant_bucket(t)].append(
        "%s: %s %r" % (t.get("rule"), t.get("kind"), t.get("text", "")))
constant_terms = (constant_buckets["by design"] + constant_buckets["player"]
                  + constant_buckets["dead"])

# --- every effect verb is one the parser knows ----------------------------
# The vocabulary is read out of the parser's own source rather than copied here, so the two
# cannot drift into the state the guard checks were in: a term whose meaning two files decide
# separately is a term nobody has read.
EFFECT_PARSER = "sim/rules/effect_parser.gd"

def parser_ops():
    try:
        src = open(EFFECT_PARSER, encoding="utf-8").read()
    except OSError:
        return None
    m = re.search(r"const OPS\s*:=\s*\[(.*?)\]", src, re.S)
    if not m:
        return None
    return set(re.findall(r'"([^"]+)"', m.group(1)))

ops_known = parser_ops()
effect_count = 0
if ops_known is not None:
    for rule in payload:
        for op in rule.get("then", []):
            text = str(op).strip()
            if not text:
                continue
            effect_count += 1
            verb = text.split()[0]
            # A state line is one of two ops and the parser's list names both, so the verb
            # here is the op the applier will receive rather than the prefix the line starts
            # with: `state.episode.x = 'a' if g else 'b'` is state.if, anything else state.set.
            if text.startswith("state.episode."):
                verb = "state.if" if " if " in text else "state.set"
            if verb not in ops_known:
                errors.append("%s: effect %r starts with %r, which is not one of the parser's "
                              "ops (%s)" % (rule["id"], text, verb, ", ".join(sorted(ops_known))))
    effect_line = ("effects: %d ops across %d rules, every verb one the parser's OPS list names "
                   "(%d verbs, read from %s)" % (effect_count, len(payload), len(ops_known),
                                                 EFFECT_PARSER))
else:
    effect_line = ("effects: %s not readable, so no effect verb was checked against the parser"
                   % EFFECT_PARSER)

# --- a state term must be under episode -----------------------------------
# The parser accepts `state.episode.<path>` and refuses anything else under `state.`, so a text
# scan that accepts any path would pass a guard the parser drops on the floor.
for rule in payload:
    for m in re.finditer(r"state\.([A-Za-z0-9_.]+)", str(rule.get("when", ""))):
        if not m.group(1).startswith("episode."):
            errors.append("%s: guard reads state.%s, and the parser accepts only "
                          "state.episode.<path>" % (rule["id"], m.group(1)))

# --- a positive belief read needs a producer ------------------------------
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

initial = set()      # (resident, fact) held before the day
granted = set()      # (resident, fact) a rule grants
broadcast = set()    # facts granted to the room
predicates = []      # outcome predicate and objective expressions, for the reader check
declared = set()     # state paths the episode says the outcome layer reads
episode = None
for path in sorted(glob.glob(EPISODES)):
    ep = json.load(open(path)).get("payload") or {}
    if "beats" not in ep:
        continue     # the event network sits beside the episode and has no payload
    episode = ep
    declared.update(str(p) for p in ep.get("outcome_state") or [])
    for b in ep.get("initial_beliefs") or []:
        initial.add((b["resident"], b["fact"]))
    for p in ep.get("outcome_predicates") or []:
        predicates.append(str(p.get("expr", "")))
    for o in ep.get("objectives") or []:
        predicates.extend(str(x) for x in o.get("scores") or [])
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

# --- a written flag needs a reader, and the outcome layer's reads are declared -----------
# A flag has two kinds of reader and they are not the same thing: a rule that tests it, and
# the outcome layer, which reads it when the day is scored. The second kind has to be
# declared, because a flag the result depends on and a flag nobody wants are identical in the
# rules file, and the tidy-up that deletes one deletes the other. So the episode names them in
# `outcome_state`, and all three directions are checked: a written flag needs a rule reader or
# a declaration, a declared path needs a rule that writes it, and an outcome expression that
# reads a state path needs it declared.
rule_readers = set()
for rule in payload:
    for path, _ in state_reads(str(rule.get("when", ""))):
        rule_readers.add(path)
expr_reads = set()
for expr in predicates:
    expr_reads.update(m.group(1) for m in re.finditer(r"state\.([A-Za-z0-9_.]+)", expr))

for path in sorted(written):
    if path in rule_readers or path in declared:
        continue
    errors.append("state.%s is written by a rule and read by nothing: no guard reads it and the "
                  "episode does not declare it in outcome_state" % path)
for path in sorted(declared):
    if path not in written:
        errors.append("state.%s is declared in the episode's outcome_state and no rule writes it: "
                      "a declaration with no producer is the same lie pointing the other way" % path)
for path in sorted(expr_reads):
    if path not in declared:
        errors.append("an outcome predicate or objective reads state.%s and the episode does not "
                      "declare it in outcome_state, so nothing tells the next tidy-up that the "
                      "result depends on it" % path)

# --- possession: a hand a guard reads is a hand something put the object in ------------
# A guard that asks whether someone holds an object is asking about state only a `move` can
# create, so it gets the same treatment the flags got, in the same three directions: a hand a
# guard reads needs a producer, a move into a hand needs a reader, and an object needs to be
# somewhere. The object side is where the same defect hid longest, because a rule that reads
# `mariam.holds obj_letter` looks exactly like a rule that works.
OBJ = {o["id"]: o for o in json.load(open("data/world/objects.json"))["payload"]}

# The one hand no producer reaches today, with the decision it waits on. An entry that
# becomes reachable fails the build, so landing the hand-off means deleting this line.
POSSESSION_PENDING = {}

hand_writes = set()      # (resident, object) a rule puts in that resident's hands
for rule in payload:
    for op in rule.get("then", []):
        m = re.match(r"\s*move\s+(\w+)\s+to\s+(\w+)\.inventory", op)
        if m:
            hand_writes.add((m.group(2), m.group(1)))
authored_hands = {(o["holder"], oid) for oid, o in OBJ.items() if o.get("holder")}
hand_reads = []
for rule in payload:
    for m in re.finditer(r"(\w+)\.holds\s+(\w+)", str(rule.get("when", ""))):
        hand_reads.append((rule["id"], m.group(1), m.group(2)))

possession_pending_seen = set()
for rid, who, obj in hand_reads:
    key = "%s.holds %s" % (who, obj)
    produced = (who, obj) in hand_writes or (who, obj) in authored_hands
    if produced:
        if key in POSSESSION_PENDING:
            errors.append("%s reads %s, and something produces it now, so the entry in "
                          "POSSESSION_PENDING is stale and has to go" % (rid, key))
        continue
    if key in POSSESSION_PENDING:
        possession_pending_seen.add(key)
        continue
    errors.append("%s: guard needs %s, and nothing puts it there: no rule moves it into that "
                  "resident's hands and the object does not start held" % (rid, key))

pred_text = " ".join(predicates)
for who, obj in sorted(hand_writes):
    read_by_rule = any(w == who and o == obj for _, w, o in hand_reads)
    read_by_pred = re.search(r"\b%s\.held\(\s*%s\s*\)" % (who, obj), pred_text)
    if not read_by_rule and not read_by_pred:
        errors.append("a rule moves %s into %s's hands and nothing reads it: no guard asks "
                      "whether %s holds it and no outcome predicate asks whether it was held"
                      % (obj, who, who))

placed = {oid for oid, o in OBJ.items() if o.get("space") or o.get("holder")}
moved = set()
for rule in payload:
    for op in rule.get("then", []):
        m = re.match(r"\s*move\s+(\w+)\s+to\s+", op)
        if m:
            moved.add(m.group(1))
for oid in sorted(OBJ):
    if oid not in placed and oid not in moved:
        errors.append("%s is nowhere: it starts in no space and no rule moves it" % oid)

# --- every state path is declared, and every declaration is written ---------------------
# The state store refuses a write to a path it was not told about, which is the right default
# and the wrong place to find out: a flag a rule writes and the episode does not declare is a
# rule that fails at runtime instead of at validation. Same shape as outcome_state, both
# directions, so a thirteenth flag cannot appear quietly.
declared_paths = set()
for path in sorted(glob.glob(EPISODES)):
    payload_ep = json.load(open(path)).get("payload") or {}
    if "beats" not in payload_ep:
        continue
    declared_paths.update(str(p) for p in payload_ep.get("state_paths") or [])
wrote_paths = written | authored
for path in sorted(wrote_paths):
    if path not in declared_paths:
        errors.append("state.%s is written by a rule or by pre_clock and the episode does not "
                      "declare it in state_paths, so the state store would refuse the write" % path)
for path in sorted(declared_paths):
    if path not in wrote_paths:
        errors.append("state.%s is declared in state_paths and nothing writes it, so the list has "
                      "outlived the flag" % path)

# --- can every term of a guard be true at the same tick? -----------------
# A producer says a term could be true; the schedule says whether anyone is in the room; and
# the two have to agree at one minute. This is the pass that separates "every term has a
# producer" from "this rule can fire", which is the gap all six of tonight's findings lived
# in. Availability is the earliest tick a belief or flag can exist, propagated until stable.
blocks = {row["resident"]: row["blocks"]
          for row in json.load(open("data/world/schedules.json"))["payload"]}
private = {s["id"] for s in json.load(open("data/world/spaces.json"))["payload"]
           if s.get("private")}
horizon = int((episode or {}).get("clock_end_t", 840))
pre_clock = (episode or {}).get("pre_clock") or {}
INF = float("inf")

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

def presence_terms(rule):
    """One predicate per space or transition term, each true at a minute that satisfies it."""
    when = str(rule.get("when", ""))
    out = []
    for m in re.finditer(r"(\w+)\.space\s*==\s*'(\w+)'", when):
        who, want = m.group(1), m.group(2)
        out.append((lambda t, who=who, want=want: space_at(who, t) == want,
                    "%s is never in %s" % (who, want)))
    for m in re.finditer(r"(\w+)\.space\s*==\s*(\w+)\.space", when):
        a, b = m.group(1), m.group(2)
        out.append((lambda t, a=a, b=b: space_at(a, t) is not None
                    and space_at(a, t) == space_at(b, t),
                    "%s and %s are never in the same space" % (a, b)))
    for m in re.finditer(r"(\w+)\.space\.private", when):
        who = m.group(1)
        out.append((lambda t, who=who: space_at(who, t) in private,
                    "%s is never in a private space" % who))
    for m in re.finditer(r"(\w+)\.transition\s+(\w+)->(\w+)", when):
        who, a, b = m.group(1), m.group(2), m.group(3)
        out.append((lambda t, who=who, a=a, b=b: space_at(who, t) == a
                    and space_at(who, t + 1) == b,
                    "%s never moves %s to %s" % (who, a, b)))
    return out

def presence_ok(rule):
    terms = presence_terms(rule)
    minutes = list(window(rule))
    for pred, why in terms:
        minutes = [t for t in minutes if pred(t)]
        if not minutes:
            return False, why + " during its window"
    return True, ""

avail_fact = {k: -10 ** 9 for k in initial}
avail_bcast = {}
avail_flag = {path: int(pre_clock.get("at_t", 0)) for path in authored}
earliest = {}

def first_minute(rule):
    when = str(rule.get("when", ""))
    need = -10 ** 9
    for who, fact, neg in belief_reads(when):
        if neg:
            continue
        need = max(need, min(avail_fact.get((who, fact), INF), avail_bcast.get(fact, INF)))
    for path, neg in state_reads(when):
        if neg:
            continue
        need = max(need, avail_flag.get(path, INF))
    if need == INF:
        return INF
    terms = presence_terms(rule)
    for t in window(rule):
        if t >= need and all(pred(t) for pred, _ in terms):
            return t
    return INF

for _ in range(200):
    changed = False
    for rule in payload:
        t = first_minute(rule)
        if t < earliest.get(rule["id"], INF):
            earliest[rule["id"]] = t
            changed = True
            for op in rule.get("then", []):
                m = re.match(r"\s*state\.episode\.([A-Za-z0-9_.]+)\s*=", op)
                if m:
                    key = "episode." + m.group(1)
                    avail_flag[key] = min(avail_flag.get(key, INF), t)
                m = re.match(r"\s*belief\.(?:gain|revise)\s+(\w+)\s+(\w+)", op)
                if m:
                    if m.group(1) == "room":
                        avail_bcast[m.group(2)] = min(avail_bcast.get(m.group(2), INF), t)
                    else:
                        key = (m.group(1), m.group(2))
                        avail_fact[key] = min(avail_fact.get(key, INF), t)
    if not changed:
        break

satisfiable = [r["id"] for r in payload if earliest.get(r["id"], INF) < INF]
blocked = [r["id"] for r in payload if earliest.get(r["id"], INF) == INF]
no_presence = [r["id"] for r in payload if not presence_ok(r)[0]]

for line in errors:
    print("guard: " + line, file=sys.stderr)
if errors:
    print("FAIL: %d guard problem(s)" % len(errors), file=sys.stderr)
    sys.exit(1)

print(parse_line)
print(effect_line)
print("guards: %d rules, every state term has a producer (%d pending)" % (len(payload), len(pending_seen)))
print("outcome: %d flags written by a rule, %d also read by a rule, %d declared as outcome inputs"
      % (len(written), len(written & rule_readers), len(declared)))
print("state: %d paths declared, %d written by a rule or pre_clock"
      % (len(declared_paths), len(wrote_paths)))
print("possession: %d hands a guard reads, %d moves into a hand, %d objects placed (%d pending)"
      % (len(hand_reads), len(hand_writes), len(placed | moved), len(possession_pending_seen)))
print("vocabulary: %d guards read a resident attribute, the form the grammar deleted"
      % len(vocabulary))
if not dump_terms:
    # A zero here would be a measurement that did no work: the term-level checks read the
    # parser's dump, and without one they have nothing to count. Say so instead of printing
    # a zero a reader would take for a pass.
    print("need terms: not measured, no parser dump at %s (set CONTRACT_DUMP)" % DUMP)
    print("constant terms: not measured, no parser dump at %s" % DUMP)
else:
    print("need terms: %d read by a rule, %d of them reachable from the authored value and the "
          "deltas the day applies" % (len(need_terms), len(need_terms) - len(unreachable_needs)))
    print("constant terms: %d of %d test a value no rule moves: %d constant by design, "
          "%d only the player can move, %d dead"
          % (len(constant_terms), len(dump_terms), len(constant_buckets["by design"]),
             len(constant_buckets["player"]), len(constant_buckets["dead"])))
    for label in ("by design", "player", "dead"):
        if constant_buckets[label]:
            print("  %s: %s" % (label, "; ".join(constant_buckets[label])))
print("presence: %d of %d guards name a space or a move nobody makes when the rule could fire"
      % (len(no_presence), len(payload)))
print("reach: %d of %d rules have a tick at which every term it evaluates can be true at once"
      % (len(satisfiable), len(payload)))
print("reach scope: time, belief, flag, space and transition terms are evaluated; every other "
      "term is assumed true, so this line does not vouch for a trait, a relationship, a held "
      "object or a visibility test (need terms are checked on the line above)")
for rid in blocked:
    rule = [r for r in payload if r["id"] == rid][0]
    ok, why = presence_ok(rule)
    print("  blocked: %s (%s)" % (rid, why if not ok else "a term is produced only by a rule that never fires"))
