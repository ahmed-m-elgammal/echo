class_name JsonNumbers
extends RefCounted
## Godot's JSON parser hands back a double for every number, so 250 arrives as
## 250.0. Every number in this content is an integer by contract, so integral
## values become ints here and a value with a real fractional part is left alone
## for the schema to reject. Without this, a float reaches world state and the
## snapshot stops being integer-only (docs/04 invariant 1).


static func integral(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			if value == round(value) and abs(value) < 1000000000000000.0:
				return int(value)
			return value
		TYPE_DICTIONARY:
			var out := {}
			for key in value.keys():
				out[key] = integral(value[key])
			return out
		TYPE_ARRAY:
			var out: Array = []
			for item in value:
				out.append(integral(item))
			return out
	return value
