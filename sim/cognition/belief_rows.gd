class_name BeliefRows
extends RefCounted
## The save shape of the belief store: rows out, rows back in, as a pair that belongs to a
## save file rather than to a mind. It lives apart from BeliefStore because the settler copies
## the store through this pair on every rule application whose effects can reach it, which
## makes it the one part of the store a reader will want to measure on its own: 226 us out and
## 270 us back for 26 rows on the development box, which is more than the rules that do not
## touch a belief cost in total.


## One row per cell, in key order, so two saves of the same state are the same array.
static func of(cells: Dictionary) -> Array:
	var keys: Array = cells.keys()
	keys.sort()
	var out: Array = []
	for key in keys:
		out.append((cells[key] as BeliefCell).to_row())
	return out


## [[resident, fact, cell], ...] for every row whose resident is in the cast. A row whose
## resident is not in the cast is dropped: the cast is content, and a save outlives one edit
## of it. The pairs come back unkeyed because the key format belongs to the store.
static func pairs(rows: Array, resident_ids: Array) -> Array:
	var out: Array = []
	for row in rows:
		if not (row is Dictionary):
			continue
		var who := String((row as Dictionary).get("resident", ""))
		if not resident_ids.has(who):
			continue
		var cell := BeliefCell.from_row(row)
		if cell.fact == "":
			continue
		out.append([who, cell.fact, cell])
	return out
