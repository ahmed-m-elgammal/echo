#!/usr/bin/env python3
"""Check an episode's authored event network: the vocabulary, the endpoints, and the
design rules that no path may skip. docs/07 D6.

Run: python3 data/validate_network.py [path-to-network.json]
"""
import json, sys, collections

VOCAB = {
 "resident.moved","resident.arrived","resident.left","object.moved","object.taken",
 "object.placed","object.read","object.looked_at","object.missing","object.appeared",
 "object.altered","conversation.held","conversation.asked","conversation.confession",
 "conversation.accused","resident.decided","resident.recalled","belief.updated",
 "space.locked","space.unlocked","space.blocked","meeting.opened","meeting.arranged",
 "meeting.voted","episode.closed","intervention.applied","intervention.rejected",
 "clock.advanced","log.compacted","log.span",
 # added by docs/07 D7 and D8, see the network's _vocabulary note
 "expectation.failed","interpretation.formed","relationship.changed",
}
KINDS = {"DIRECT","ENABLING","CONTRIBUTING","PREVENTING","INTERPRETATION"}

def main(path):
    net = json.load(open(path))
    nodes = {n["type"]: n for n in net["nodes"]}
    errs, warns = [], []

    for t, n in nodes.items():
        if t not in VOCAB:
            errs.append(f"type not in the closed vocabulary: {t}")
        if n["phase"] not in (0, 1, 2, 3):
            errs.append(f"{t}: phase {n['phase']} outside 0..3")
        if not 0 <= n["priority"] <= 100:
            errs.append(f"{t}: priority {n['priority']} outside 0..100")
        if not 0 <= n["notability_base"] <= 1000:
            errs.append(f"{t}: notability_base {n['notability_base']} outside 0..1000")

    adj = collections.defaultdict(list)
    for e in net["edges"]:
        if e["from"] not in nodes:
            errs.append(f"edge from unknown node {e['from']}")
            continue
        if e["to"] not in nodes:
            errs.append(f"edge to unknown node {e['to']}")
            continue
        for k in e["kinds"]:
            if k not in KINDS:
                errs.append(f"edge {e['from']}->{e['to']}: unknown kind {k}")
        adj[e["from"]].append(e["to"])
    for t in VOCAB:
        if t not in nodes:
            warns.append(f"declared in the vocabulary but absent from this network: {t}")

    def reaches(src, dst, blocked=None):
        if src not in nodes or dst not in nodes:
            return False
        seen, q = {src}, collections.deque([src])
        while q:
            cur = q.popleft()
            for nxt in adj[cur]:
                if nxt == blocked or nxt in seen:
                    continue
                if nxt == dst:
                    return True
                seen.add(nxt); q.append(nxt)
        return False

    for r in net.get("rules", []):
        if "via" in r:
            if not reaches(r["from"], r["to"], blocked=r["via"]):
                warns.append(f"rule {r['id']}: no path from {r['from']} to {r['to']}, rule cannot be violated")
            if reaches(r["from"], r["to"]) and not _via_forced(adj, r["from"], r["to"], r["via"]):
                errs.append(f"rule {r['id']} violated: {r['from']} reaches {r['to']} without {r['via']}")
        if "via_any" in r:
            for n in nodes:
                if n == r["to"]:
                    continue
                if adj and not any(reaches(v, r["to"]) for v in r["via_any"]) and n in adj:
                    pass
            inbound = [e["from"] for e in net["edges"] if e["to"] == r["to"]]
            for src in inbound:
                if src not in r["via_any"]:
                    errs.append(f"rule {r['id']} violated: {src} reaches {r['to']} directly")

    print(f"nodes {len(nodes)}, edges {len(net['edges'])}, rules {len(net.get('rules', []))}")
    for w in warns:
        print("  warn:", w)
    for e in errs:
        print("  FAIL:", e)
    if errs:
        print(f"FAIL: {len(errs)} problem(s) in {path}")
        return 1
    print(f"PASS: network is closed, endpoints resolve, {len(net.get('rules', []))} design rules hold")
    return 0

def _via_forced(adj, src, dst, via):
    """Every path src->dst must pass through `via`."""
    seen, q = {src}, collections.deque([src])
    while q:
        cur = q.popleft()
        for nxt in adj[cur]:
            if nxt == dst:
                return False          # a path reached dst without touching `via`
            if nxt == via or nxt in seen:
                continue
            seen.add(nxt); q.append(nxt)
    return True

if __name__ == "__main__":
    p = sys.argv[1] if len(sys.argv) > 1 else "data/episodes/the_missing_letter.event_network.json"
    sys.exit(main(p))
