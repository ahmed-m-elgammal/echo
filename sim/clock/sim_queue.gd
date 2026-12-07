class_name SimQueue
extends RefCounted
## A binary min-heap keyed on (t, phase, priority, seq) and nothing else.
## That key is a total order, so two items in the same second always resolve the
## same way and a replay reproduces the order exactly (docs/03, docs/07 D1).
##
## O(log n) push and pop, no sort on the hot path, and no reliance on insertion
## order or on instance ids.

var _items: Array = []


func size() -> int:
	return _items.size()


func is_empty() -> bool:
	return _items.is_empty()


func push(item: Dictionary) -> void:
	_items.append(item)
	_sift_up(_items.size() - 1)


func peek() -> Dictionary:
	return _items[0] if not _items.is_empty() else {}


func pop() -> Dictionary:
	if _items.is_empty():
		return {}
	var top: Dictionary = _items[0]
	var last: Dictionary = _items.pop_back()
	if not _items.is_empty():
		_items[0] = last
		_sift_down(0)
	return top


## Drops one item by id and rebuilds the heap. A cancel is rare and the queue is
## small, so O(n) here buys the property that what is pending is exactly what is
## in the queue, and therefore exactly what the snapshot carries.
func remove(id: String) -> bool:
	var kept: Array = []
	for item in _items:
		if String(item["id"]) != id:
			kept.append(item)
	if kept.size() == _items.size():
		return false
	from_array(kept)
	return true


## Everything queued, in pop order. Used by the snapshot, never by the tick.
func to_array() -> Array:
	var copy: Array = _items.duplicate(true)
	copy.sort_custom(func(a, b): return before(a, b))
	return copy


func from_array(items: Array) -> void:
	_items = []
	for item in items:
		_items.append(item)
	for i in range((_items.size() >> 1) - 1, -1, -1):
		_sift_down(i)


static func before(a: Dictionary, b: Dictionary) -> bool:
	if int(a["t"]) != int(b["t"]):
		return int(a["t"]) < int(b["t"])
	if int(a["phase"]) != int(b["phase"]):
		return int(a["phase"]) < int(b["phase"])
	if int(a["priority"]) != int(b["priority"]):
		return int(a["priority"]) < int(b["priority"])
	return int(a["seq"]) < int(b["seq"])


func _sift_up(index: int) -> void:
	var child := index
	while child > 0:
		var parent := (child - 1) >> 1
		if not before(_items[child], _items[parent]):
			return
		var swap: Dictionary = _items[parent]
		_items[parent] = _items[child]
		_items[child] = swap
		child = parent


func _sift_down(index: int) -> void:
	var parent := index
	var count := _items.size()
	while true:
		var left := (parent << 1) + 1
		if left >= count:
			return
		var smallest := left
		var right := left + 1
		if right < count and before(_items[right], _items[left]):
			smallest = right
		if not before(_items[smallest], _items[parent]):
			return
		var swap: Dictionary = _items[parent]
		_items[parent] = _items[smallest]
		_items[smallest] = swap
		parent = smallest
