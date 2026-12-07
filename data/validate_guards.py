#!/usr/bin/env python3
"""Every guard term in the rules has a producer.

A predicate that names a path nothing can write is a rule that can never fire, and the
day runs green without it: the seed the whole chain hangs on tested
`state.weather.floor_wet`, a field no file in the repository produces, and the run fired
all ten beats and closed its horizon anyway. A guard is only worth what writes it, so
this scans the nineteen rules' `when` terms against the effects docs/01 allows.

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
            written.add(m.group(1))

authored = set()
for path in sorted(glob.glob(EPISODES)):
    pre = (json.load(open(path)).get("payload") or {}).get("pre_clock") or {}
    authored.update((pre.get("state") or {}).keys())

def classify(rule_id, path, written, authored):
    """What is wrong with one state term, by namespace. docs/01 applies a pre_clock.state
    key as-is into world state, so a guard reads it as state.<key>; a rule's effect writes
    state.episode.<path>. The two are different stores, so neither can satisfy the other:
    a pre_clock key named "weather.floor_wet" does not produce state.episode.weather..., and
    a then op setting state.episode.foo does not produce state.foo."""
    if path.startswith("episode."):
        flag = path[len("episode."):]
        if flag in written:
            return []
        if flag in PENDING:
            return ["PENDING"]
        return ["%s: guard tests state.episode.%s, and no rule's then sets it, so the guard "
                "can never be true" % (rule_id, flag)]
    if path in authored:
        return []
    return ["%s: guard tests state.%s, and no episode's pre_clock.state writes that path, "
            "so nothing can ever produce it" % (rule_id, path)]


def self_test():
    """The check proves it can fail before it judges the content, because a validator that
    has never been seen to reject anything is a validator nobody should trust."""
    cases = [
        ("episode.foo", {"foo"}, set(), True),
        ("foo", set(), {"foo"}, True),
        ("weather.floor_wet", set(), set(), False),
        ("episode.foo", set(), {"foo"}, False),
        ("foo", {"foo"}, set(), False),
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

for line in errors:
    print("guard: " + line, file=sys.stderr)
if errors:
    print("FAIL: %d guard term(s) with no producer" % len(errors), file=sys.stderr)
    sys.exit(1)
print("guards: %d rules, every state term has a producer (%d pending)" % (len(payload), len(pending_seen)))
