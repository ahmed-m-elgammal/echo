#!/usr/bin/env python3
"""Contract check for the machine schema: it must be able to validate its own
documented example, and every data file must satisfy the envelope.

Dependency-free on purpose, like data/validate_data.py, so CI needs no pip
install. Three checks, in the order they earn their keep:

1. Every `required` name on every object definition exists in that object's
   `properties` (or is matched by `patternProperties`). A required name with no
   matching property is unsatisfiable once `additionalProperties` is false, so
   the definition rejects every instance. That is how `eventRecord` required
   `salience` after docs/07 D5 renamed the field to `notability`: no event
   record could validate, in either spelling.
2. The canonical event record from docs/02 validates against `eventRecord`.
   The docs' worked example is the contract's own test fixture; if the schema
   rejects it, one of the two is wrong and CI should say so.
3. Every data/ file validates against the envelope. The authored event network
   is exempt: it is a graph of event types, not an entity payload, and
   data/validate_network.py owns it (docs/07 D6).

Run: python3 tests/schema_contract_check.py
"""

import glob
import json
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SCHEMA_PATH = os.path.join(ROOT, "data", "schema", "echo.schema.json")
FIXTURE_PATH = os.path.join(ROOT, "tests", "fixtures", "event_docs02.json")
EXEMPT_KINDS = {"event_network"}

errors = []


def err(msg):
    errors.append(msg)


# --- a small JSON Schema subset, covering exactly the keywords the schema uses


def resolve(ref, root):
    node = root
    for part in ref.lstrip("#/").split("/"):
        node = node[part]
    return node


def validate(value, schema, root, path):
    if schema is True or schema == {}:
        return
    if schema is False:
        err("%s: schema is false" % (path or "<root>"))
        return
    if "$ref" in schema:
        validate(value, resolve(schema["$ref"], root), root, path)
    if "const" in schema and value != schema["const"]:
        err("%s: expected const %r, got %r" % (path, schema["const"], value))
    if "enum" in schema and value not in schema["enum"]:
        err("%s: %r not in %r" % (path, value, schema["enum"]))
    if "type" in schema:
        wanted = schema["type"] if isinstance(schema["type"], list) else [schema["type"]]
        if not any(_is_type(value, t) for t in wanted):
            err("%s: expected type %r, got %s" % (path, wanted, type(value).__name__))
            return
    if isinstance(value, str) and "pattern" in schema:
        if not re.search(schema["pattern"], value):
            err("%s: %r does not match %r" % (path, value, schema["pattern"]))
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            err("%s: %r below minimum %r" % (path, value, schema["minimum"]))
        if "maximum" in schema and value > schema["maximum"]:
            err("%s: %r above maximum %r" % (path, value, schema["maximum"]))
    if "anyOf" in schema:
        if not any(not _errors_for(value, sub, root, path) for sub in schema["anyOf"]):
            err("%s: matches none of anyOf" % path)
    if isinstance(value, dict):
        props = schema.get("properties", {})
        patterns = schema.get("patternProperties", {})
        for name in schema.get("required", []):
            if name not in value:
                err("%s: missing required %r" % (path or "<root>", name))
        for name, sub in value.items():
            hit = False
            if name in props:
                hit = True
                validate(sub, props[name], root, "%s.%s" % (path, name))
            for pat, sub_schema in patterns.items():
                if re.search(pat, name):
                    hit = True
                    validate(sub, sub_schema, root, "%s.%s" % (path, name))
            if not hit and schema.get("additionalProperties", True) is False:
                err("%s: unexpected property %r" % (path or "<root>", name))
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            err("%s: fewer than %d items" % (path, schema["minItems"]))
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            err("%s: more than %d items" % (path, schema["maxItems"]))
        if "items" in schema:
            for i, item in enumerate(value):
                validate(item, schema["items"], root, "%s[%d]" % (path, i))


def _errors_for(value, schema, root, path):
    before = len(errors)
    validate(value, schema, root, path)
    found = errors[before:]
    del errors[before:]
    return found


def _is_type(value, wanted):
    return {
        "object": isinstance(value, dict),
        "array": isinstance(value, list),
        "string": isinstance(value, str),
        "boolean": isinstance(value, bool),
        "null": value is None,
        "integer": isinstance(value, int) and not isinstance(value, bool),
        "number": isinstance(value, (int, float)) and not isinstance(value, bool),
    }.get(wanted, False)


# --- the three checks


def check_required_has_properties(schema):
    def walk(node, where):
        if isinstance(node, dict):
            # Only where the node also declares properties: a partial
            # assertion inside anyOf ({"required": ["x"]}) is legal on its own.
            if "required" in node and "properties" in node and isinstance(node["required"], list):
                props = node.get("properties", {})
                patterns = list(node.get("patternProperties", {}))
                for name in node["required"]:
                    covered = name in props or any(re.search(p, name) for p in patterns)
                    if not covered:
                        err(
                            "%s: required %r has no property of that name, so no "
                            "instance can satisfy it" % (where, name)
                        )
            for key, value in node.items():
                if key in ("properties", "$defs", "patternProperties"):
                    for name, sub in value.items():
                        walk(sub, "%s/%s" % (where, name))
                elif key not in ("required", "enum", "const"):
                    walk(value, where)
        elif isinstance(node, list):
            for item in node:
                walk(item, where)

    for name, definition in schema.get("$defs", {}).items():
        walk(definition, "$defs/" + name)


def check_documented_example(schema):
    record = resolve("#/$defs/eventRecord", schema)
    with open(FIXTURE_PATH, encoding="utf-8") as handle:
        example = json.load(handle)
    validate(example, record, schema, "eventRecord(docs/02 example)")


def check_data_files(schema):
    for path in sorted(glob.glob(os.path.join(ROOT, "data", "**", "*.json"), recursive=True)):
        rel = os.path.relpath(path, ROOT)
        if rel.startswith(os.path.join("data", "schema")):
            continue
        with open(path, encoding="utf-8") as handle:
            doc = json.load(handle)
        if isinstance(doc, dict) and doc.get("kind") in EXEMPT_KINDS:
            print("  skip %s (kind %r: a graph, owned by validate_network.py)" % (rel, doc["kind"]))
            continue
        before = len(errors)
        validate(doc, schema, schema, rel)
        if len(errors) == before:
            print("  ok   %s" % rel)


def main():
    with open(SCHEMA_PATH, encoding="utf-8") as handle:
        schema = json.load(handle)
    print("schema contract")
    check_required_has_properties(schema)
    check_documented_example(schema)
    check_data_files(schema)
    if errors:
        print("\nFAIL: %d contract error(s)" % len(errors))
        for line in errors:
            print("  " + line)
        return 1
    print("\nPASS: required lists, docs/02 example and data files all satisfy the schema")
    return 0


if __name__ == "__main__":
    sys.exit(main())
