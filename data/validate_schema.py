#!/usr/bin/env python3
"""Check every authored record against the schema subset the loader implements:
type, required, properties, additionalProperties, minimum, maximum, enum, items,
minItems, $ref. It is the same subset sim/content/schema_check.gd enforces, run
without Godot, so a bound that would refuse a real record fails here first.

Run: python3 data/validate_schema.py
"""
import json, glob, os
S=json.load(open('data/schema/echo.schema.json'))
DEFS=S['$defs']
WORLD=[("world/traits.json","trait"),("world/needs.json","need"),("world/actions.json","action"),
("world/facts.json","fact"),("world/spaces.json","space"),("world/locations.json","location"),
("world/objects.json","object"),("world/residents.json","resident"),("world/goals.json","goal"),
("world/relationships.json","relationship"),("world/schedules.json","schedule"),
("world/plans.json","plan"),("world/rules.json","rule")]
errs=[]
def deref(sc):
    while isinstance(sc,dict) and '$ref' in sc:
        sc=DEFS[sc['$ref'].split('/')[-1]]
    return sc
def check(value, sc, path, defname):
    sc=deref(sc)
    if not isinstance(sc,dict): return
    t=sc.get('type')
    if t=='object' or (t is None and isinstance(value,dict) and 'properties' in sc):
        if not isinstance(value,dict):
            errs.append(f"{path}: expected object"); return
        for k in sc.get('required',[]):
            if k not in value: errs.append(f"{path}: missing required {k}")
        props=sc.get('properties',{})
        for k,v in value.items():
            if k.startswith('_'): continue
            if k in props: check(v,props[k],f"{path}.{k}",defname)
            elif sc.get('additionalProperties') is False:
                errs.append(f"{path}: key {k} not allowed by {defname}")
    elif t=='array':
        if not isinstance(value,list):
            errs.append(f"{path}: expected array"); return
        it=sc.get('items')
        if isinstance(it,dict):
            for i,v in enumerate(value): check(v,it,f"{path}[{i}]",defname)
        if 'minItems' in sc and len(value)<sc['minItems']: errs.append(f"{path}: fewer than {sc['minItems']} items")
    elif t=='integer':
        if isinstance(value,bool) or not isinstance(value,int):
            errs.append(f"{path}: expected integer, got {type(value).__name__}"); return
        if 'minimum' in sc and value<sc['minimum']: errs.append(f"{path}: {value} < minimum {sc['minimum']}")
        if 'maximum' in sc and value>sc['maximum']: errs.append(f"{path}: {value} > maximum {sc['maximum']}")
    elif t=='string':
        if not isinstance(value,str): errs.append(f"{path}: expected string")
    elif t=='boolean':
        if not isinstance(value,bool): errs.append(f"{path}: expected boolean")
    if 'enum' in sc and value not in sc['enum']: errs.append(f"{path}: {value!r} not in enum")
n=0
for rel,defname in WORLD:
    p=os.path.join('data',rel)
    if not os.path.exists(p): continue
    doc=json.load(open(p))
    for i,row in enumerate(doc.get('payload',[])):
        check(row,DEFS[defname],f"{rel}[{i}]",defname); n+=1
# episode + tuning + event text
ep=json.load(open('data/episodes/the_missing_letter.json'))
check(ep['payload'],DEFS['episode'],'episode','episode'); n+=1
tu=json.load(open('data/world/tuning.json'))
check(tu['payload'],DEFS['tuning'],'tuning','tuning'); n+=1
for i,row in enumerate(json.load(open('data/world/event_text.json'))['payload']):
    check(row,DEFS['event_text'],f"event_text[{i}]",'event_text'); n+=1
print(f"checked {n} records against the schema subset the loader implements")
if errs:
    print(f"FAIL: {len(errs)} violations")
    for e in errs[:40]: print("  -",e)
else:
    print("PASS: no record violates a bound, a required field, or an additionalProperties rule")
