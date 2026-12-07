class_name Snapshot
extends RefCounted
## Serialisation and the digest. The digest is a function of state, not of
## history (docs/04 invariant 8): the log and its head are in the snapshot so a
## restore is exact, and out of the digest so two paths that reach the same
## world hash the same.
##
## Canonical JSON means sorted keys at every level and full integer precision,
## so the hash cannot depend on the order a dictionary happened to be built in.

const VERSION := 1
const NOT_STATE := ["log", "log_head"]


static func digest(snapshot: Dictionary) -> String:
	var state := {}
	for key in snapshot.keys():
		if NOT_STATE.has(String(key)):
			continue
		state[String(key)] = snapshot[key]
	return canonical(state).sha256_text()


static func canonical(value: Variant) -> String:
	return JSON.stringify(value, "", true, true)


## True when a float reached state. The contract forbids it, so the snapshot
## test calls this and fails loudly instead of letting the drift show up later
## as a replay mismatch on another platform.
static func contains_float(value: Variant) -> bool:
	match typeof(value):
		TYPE_FLOAT:
			return true
		TYPE_DICTIONARY:
			for key in value.keys():
				if contains_float(value[key]):
					return true
		TYPE_ARRAY:
			for item in value:
				if contains_float(item):
					return true
	return false
