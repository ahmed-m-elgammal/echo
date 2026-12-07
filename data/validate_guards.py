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

for rule in payload:
    when = str(rule.get("when", ""))
    for path in sorted(set(re.findall(r"state\.([A-Za-z0-9_.]+)", when))):
        if path in authored:
            continue
        if not path.startswith("episode."):
            errors.append("%s: guard tests state.%s, and neither a rule's then nor any "
                          "episode's pre_clock.state writes it, so nothing can ever produce it"
                          % (rule["id"], path))
            continue
        flag = path[len("episode."):]
        if flag in written:
            continue
        if flag in PENDING:
            pending_seen.add(flag)
            continue
        errors.append("%s: guard tests state.episode.%s, and no rule's then sets it, so the "
                      "guard can never be true" % (rule["id"], flag))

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
