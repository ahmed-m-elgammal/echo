class_name MemoryStore
extends RefCounted
## The memory store for one resident: which events they encoded, with what
## strength, and which of them a cue can bring back (docs/03 §3).
##
## `activation_milli` is the score, and it carries the retrieval threshold as an
## offset, so a non-negative score means "recalled". The terms are the ones the two
## documents agree on: the base-level decay term (docs/03), the salience offset
## (belief-and-memory §4.4), an exact-tag overlap bonus (docs/03), the fan-weighted
## spreading term (§4.5), and the soft-slot mismatch penalty (§4.7). The noise is
## docs/03's +/- 250 milli from the resident's own stream, drawn once per attempt,
## because one attempt has one noise term: drawing per candidate would let a big
## candidate set inflate the winner.
##
## Bounded: `live_cap` chunks, a cold line per eviction. Eviction releases the chunk's
## pin, which is what makes "zero means evictable" true.

const STREAM_PREFIX := "memory:"
const MAX_OVERLAP := 5

var actor: StringName
var _chunks: Dictionary = {}
var _index: Dictionary = {}
var _fan: Dictionary = {}
var _cold: Array = []
var _next := 1
## The last second this store was asked about. encode, activation, retrieve and
## reinforce all see it, so forgetting can ask "cold for a day" without every
## caller having to hand it a clock.
var _now := 0
var _pins: PinLedger
var _t: Dictionary
var _diagnostics: Array = []

func _init(who: StringName, tuning: Dictionary, pins: PinLedger = null) -> void:
	actor = who
	_t = tuning.duplicate(true)
	_pins = pins

## Encoding is selective: below the threshold the resident simply does not form the
## memory. Returns the chunk id, or "" when nothing was encoded.
func encode(event_id: String, salience: int, tags: Array, t: int) -> String:
	if event_id == "" or salience < _int("encode_threshold"):
		return ""
	var kept: Array = []
	for tag in tags:
		var text := str(tag)
		if text != "" and not kept.has(text):
			kept.append(text)
	var chunk := MemoryChunk.new()
	chunk.id = "%s:m%03d" % [str(actor), _next]
	_next += 1
	chunk.event_id = event_id
	chunk.tags = kept
	chunk.salience = salience
	chunk.salience_offset_milli = _offset_for(salience)
	chunk.encoded_t = t
	chunk.use_t1 = t
	chunk.retrievals = 1
	_now = maxi(_now, t)
	_chunks[chunk.id] = chunk
	for tag in kept:
		if not _index.has(tag):
			_index[tag] = []
		_index[tag].append(chunk.id)
		_fan[tag] = int(_fan.get(tag, 0)) + 1
	if _pins != null:
		_pins.hold(event_id, chunk.id)
	while _chunks.size() > _int("live_cap"):
		_evict_weakest(t)
	return chunk.id

## The contract's `activation`: one chunk, a plain tag list, no noise and no
## threshold verdict. It is what the debug view prints and what a test compares.
func activation(memory_id: String, tags: Array, t: int) -> int:
	_now = maxi(_now, t)
	var chunk: MemoryChunk = _chunks.get(memory_id)
	if chunk == null:
		return -1000000000
	return _score(chunk, RetrievalCue.make([], tags), t)

## Top `top_k` above threshold, strongest first. Ties break on chunk id, so two
## equally strong memories still resolve the same way twice.
func retrieve(cue: RetrievalCue, t: int, rng: SimRng) -> Array:
	_now = maxi(_now, t)
	var candidates := _candidates(cue)
	if candidates.is_empty():
		return []
	var noise := _noise(rng, t)
	var scored: Array = []
	for id in candidates:
		var chunk: MemoryChunk = _chunks[id]
		if chunk.archived or not _passes_hard(chunk, cue.hard_strings()):
			continue
		scored.append({"chunk": chunk, "a": _score(chunk, cue, t), "missed": _misses(chunk, cue.soft_strings())})
	scored.sort_custom(func(a, b): return int(a["a"]) > int(b["a"]) if int(a["a"]) != int(b["a"]) else str(a["chunk"].id) < str(b["chunk"].id))
	var out: Array = []
	for row in scored:
		var total := int(row["a"]) + noise
		if total < 0:
			continue
		var chunk: MemoryChunk = row["chunk"]
		out.append(MemoryHit.make(chunk, total, MemoryHit.hesitation_milli(total), row["missed"]))
		if out.size() >= _int("top_k"):
			break
	return out

func reinforce(memory_id: String, t: int) -> void:
	_now = maxi(_now, t)
	var chunk: MemoryChunk = _chunks.get(memory_id)
	if chunk == null:
		return
	chunk.use(t)

## Deletion, in the tiers §4.9 describes. "cap" brings the store back under the
## live ceiling; "stale" moves memories that have been cold for a day to a summary
## line. Forgetting is not retrieval failure: a memory that merely scored below
## threshold stays, and a better cue brings it back.
##
## Both tiers need the clock, and this store only knows the seconds it has been
## asked about, so `now_t` defaults to the last of them. Scoring a memory at its own
## last retrieval is a lag of one for every chunk, which is the same score for all of
## them: a tier that can never fire, and an eviction ordered by insertion.
func forget(policy: String, now_t: int = -1) -> int:
	var now := now_t if now_t >= 0 else _now
	var before := _chunks.size()
	if policy == "stale":
		for id in _chunks.keys():
			var chunk: MemoryChunk = _chunks[id]
			if chunk.archived:
				continue
			var cold_since := chunk.last_retrieved_t if chunk.last_retrieved_t > 0 else chunk.encoded_t
			# Cold is "below the recall line for a day" (belief-and-memory 4.9).
			if now - cold_since > 1440 and _score(chunk, RetrievalCue.new(), now) < 0:
				_archive(chunk)
	while _chunks.size() > _int("live_cap"):
		_evict_weakest(now)
	return before - _chunks.size()

func live_count() -> int:
	return _chunks.size()

func cold_count() -> int:
	return _cold.size()

func chunk(memory_id: String) -> MemoryChunk:
	return _chunks.get(memory_id)

func diagnostics() -> Array:
	return _diagnostics

## Sorted by chunk id, so two stores holding the same memories serialise to the same
## bytes whatever order they were encoded in.
func to_list() -> Array:
	var rows: Array = []
	var ids: Array = _chunks.keys()
	ids.sort()
	for id in ids:
		rows.append((_chunks[id] as MemoryChunk).to_dict(str(actor)))
	for line in _cold:
		rows.append(line.duplicate(true))
	return rows

func from_list(rows: Array) -> void:
	_chunks = {}
	_index = {}
	_fan = {}
	_cold = []
	_next = 1
	for row in rows:
		if not (row is Dictionary):
			continue
		var chunk := MemoryChunk.from_dict(row)
		if chunk.archived:
			_cold.append(row.duplicate(true))
			continue
		_chunks[chunk.id] = chunk
		_next = maxi(_next, _next_from(chunk.id))
		# A restored store has been alive at least as long as its newest memory, so
		# that is the floor for the clock forgetting ranks against.
		_now = maxi(_now, maxi(chunk.encoded_t, chunk.use_t1))
		for tag in chunk.tags:
			if not _index.has(str(tag)):
				_index[str(tag)] = []
			_index[str(tag)].append(chunk.id)
			_fan[str(tag)] = int(_fan.get(str(tag), 0)) + 1
		if _pins != null:
			_pins.hold(chunk.event_id, chunk.id)

func _next_from(id: String) -> int:
	var at := id.rfind(":m")
	if at < 0:
		return 1
	return int(id.substr(at + 2)) + 1

func _candidates(cue: RetrievalCue) -> Array:
	var seen := {}
	var out: Array = []
	# No cue at all is a real question ("what surfaces on its own?"), so it scans the
	# bounded store instead of retrieving nothing.
	if cue.is_empty():
		var ids: Array = _chunks.keys()
		ids.sort()
		return ids
	for tag in cue.tags():
		for id in _index.get(tag, []):
			if not seen.has(id):
				seen[id] = true
				out.append(id)
	return out

func _passes_hard(chunk: MemoryChunk, hard: Array) -> bool:
	for tag in hard:
		if not chunk.has_tag(str(tag)):
			return false
	return true

func _misses(chunk: MemoryChunk, soft: Array) -> Array:
	var out: Array = []
	for tag in soft:
		if not chunk.has_tag(str(tag)):
			out.append(str(tag))
	return out

## base + salience offset + overlap bonus + spreading - mismatch - threshold.
func _score(chunk: MemoryChunk, cue: RetrievalCue, t: int) -> int:
	var soft := cue.soft_strings()
	# Recall iff A >= tau with tau negative, so the store adds the magnitude and a
	# non-negative score is the same test. Subtracting it made every retrieval 4000 milli
	# harder than the model describes.
	var score := chunk.base_level_milli(t) + chunk.salience_offset_milli + _int("retrieval_threshold_milli")
	var present := 0
	var missed := 0
	var spreading := 0
	for tag in soft:
		if chunk.has_tag(tag):
			present += 1
			# max(0, S - ln fan) per matching tag: the textbook fan term, clamped, and
			# never divided by the cue size, which made the threshold's meaning depend on
			# how many tags the caller passed.
			var fan := maxi(1, int(_fan.get(tag, 1)))
			spreading += maxi(0, _int("association_max_milli") - roundi(log(fan * 1.0) * 1000.0))
		else:
			missed += 1
	score += mini(present, MAX_OVERLAP) * _int("overlap_bonus_milli") + spreading
	score -= missed * _int("mismatch_penalty_milli")
	return score

func _noise(rng: SimRng, t: int) -> int:
	var span := _int("noise_milli")
	if span <= 0:
		return 0
	var stream := "%s%s:%d" % [STREAM_PREFIX, str(actor), t]
	return rng.draw(stream, 2 * span + 1) - span

## Authored salience onto the activation offset: the floor at the encode threshold, the
## span at 1000. The floor is negative on purpose, so the least salient memory sits below
## the recall line with a cue still able to reach it.
func _offset_for(salience: int) -> int:
	var threshold := _int("encode_threshold")
	var span := _int("offset_span_milli")
	var floor_offset := _int("offset_floor_milli")
	if salience <= threshold or threshold >= 1000:
		return floor_offset
	return floor_offset + (salience - threshold) * (span - floor_offset) / maxi(1, 1000 - threshold)

## Lowest score first, oldest then id to break ties: deterministic eviction order.
func _evict_weakest(t: int) -> void:
	var worst := ""
	var worst_score := 1 << 30
	var worst_t := 1 << 30
	for id in _chunks.keys():
		var chunk: MemoryChunk = _chunks[id]
		var score := _score(chunk, RetrievalCue.new(), t)
		if score < worst_score or (score == worst_score and chunk.encoded_t < worst_t) \
				or (score == worst_score and chunk.encoded_t == worst_t and str(id) < worst):
			worst = id
			worst_score = score
			worst_t = chunk.encoded_t
	if worst == "":
		return
	_archive(_chunks[worst])

func _archive(chunk: MemoryChunk) -> void:
	chunk.archived = true
	if _pins != null:
		_pins.release(chunk.event_id, chunk.id)
	for tag in chunk.tags:
		var bucket: Array = _index.get(str(tag), [])
		bucket.erase(chunk.id)
		if bucket.is_empty():
			_index.erase(str(tag))
		_fan[str(tag)] = maxi(0, int(_fan.get(str(tag), 1)) - 1)
	_chunks.erase(chunk.id)
	_cold.append({"resident": str(actor), "id": chunk.id, "event": chunk.event_id, "summary": chunk.summary_key, "valence_milli": chunk.valence_milli, "archived": true})
	while _cold.size() > _int("cold_cap"):
		_cold.pop_front()

func _int(key: String) -> int:
	return int(_t.get(key, 0))
