class_name SaveMigrations
extends RefCounted
## Version bumps and the migration that keeps an old save loadable. A shape change
## lands with its migration in the same commit, so a save written yesterday is
## still a save today (docs/04: "bump it on any change to the shape").
##
## v1 -> v2, three changes at once because none of them shipped in between:
##   - the snapshot stops carrying the log and carries log_head instead
##     (docs/04 invariant 9). A v1 log is history: restore still accepts it under
##     the one key it reads, and drops it otherwise.
##   - the event-id counter becomes checkpoint state (docs/02 "Event ids"). A v1
##     save never had it, so it is derived from the highest id in the log it does
##     carry, which keeps every name in that save pointing at the same moment.
##   - memory and pins join the snapshot as empty, because a v1 world had neither.
##
## v2 -> v3: beliefs join the snapshot, empty for a save written before the store
## existed. Nothing is derived from anything else: a v2 world held no beliefs, so an
## empty list is that world's state and not a guess about it.

const CURRENT := 3


static func supported(version: int) -> bool:
	return version >= 1 and version <= CURRENT


static func migrate(snapshot: Dictionary) -> Dictionary:
	var out: Dictionary = snapshot.duplicate(true)
	var version := int(out.get("v", 0))
	if version <= 1:
		out["next_event_id"] = next_id_from(out.get("log", []))
		out["memories"] = []
		out["pins"] = {"refs": {}, "holders": {}}
		version = 2
	if version <= 2:
		out["beliefs"] = []
		version = 3
	out["v"] = version
	return out


## One past the highest id the records carry. Gaps are fine: ids are names, so the
## counter only has to be ahead of every name already in use.
static func next_id_from(records: Variant) -> int:
	var highest := 0
	if records is Array:
		for record in records:
			if record is Dictionary and EventRecord.is_event_id(String(record.get("id", ""))):
				highest = maxi(highest, int(String(record["id"]).substr(3)))
	return highest + 1
