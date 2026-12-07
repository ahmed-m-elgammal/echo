#!/usr/bin/env python3
"""Every guard term in the rules has a producer.

A predicate that names a path nothing can write is a rule that can never fire, and the
day runs green without it: the seed the whole chain hangs on tested
`state.weather.floor_wet`, a field no file in the repository produces, and the run fired
all ten beats and closed its horizon anyway. A guard is only worth what writes it, so
this scans the nineteen rules' `when` terms against the effects docs/01 allows.

Two properties, both from docs/01:

  * an effect can write `state.episode.<path>` and nothing else under `state.`, so any
    other `state.<group>...` test has no producer by construction;
  * a `state.episode.<path>` test needs a `then` op that sets it, because a flag no rule
    sets is a guard no rule can satisfy.

Exit status is 1 when either fails. A term that is waiting on content somebody still has
to author goes in PENDING with the reason and the owner; an entry that is no longer
needed fails the build, so the list cannot rot.
"""
import json
import re
import sys

RULES = "data/world/rules.json"

# Terms that are known to be unproduced today, each with the commit that should delete it.
PENDING = {
    "letter_missing_public":
        "no rule sets it; the rule that makes the loss public is still to be authored",
}

errors = []
pending_seen = set()

payload = json.load(open(RULES))["payload"]
written = set()
for rule in payload:
    for op in rule.get("then", []):
        m = re.match(r"\s*state\.episode\.([A-Za-z0-9_.]+)\s*=", op)
        if m:
            written.add(m.group(1))

for rule in payload:
    when = str(rule.get("when", ""))
    for path in sorted(set(re.findall(r"state\.([A-Za-z0-9_.]+)", when))):
        if not path.startswith("episode."):
            errors.append("%s: guard tests state.%s, and docs/01 lets an effect write only "
                          "state.episode.<path>, so nothing can ever produce it" % (rule["id"], path))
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
