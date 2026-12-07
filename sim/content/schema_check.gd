class_name SchemaCheck
extends RefCounted
## Validates a value against the subset of JSON Schema that
## data/schema/echo.schema.json actually uses.
##
## Supported: $ref (#/$defs/Name), type (single or list), enum, const, pattern,
## minimum, maximum, minItems, maxItems, items, properties, patternProperties,
## required, additionalProperties (bool or schema). Nothing else appears in the
## schema today; if a keyword turns up that this file does not know, validation
## fails loudly on it rather than passing the record.
##
## Every problem comes back as {path, message}: path is a dotted/indexed trail
## from the value root, so the loader can turn it into file and line.

const MAX_ERRORS := 60
const MAX_DEPTH := 64
const KNOWN_KEYWORDS := [
	"$ref", "type", "enum", "const", "pattern", "minimum", "maximum",
	"minItems", "maxItems", "items", "properties", "patternProperties",
	"required", "additionalProperties", "description", "title", "$schema",
	"$id", "version", "conventions", "$defs", "anyOf", "allOf", "oneOf",
]

var _root: Dictionary
var _errors: Array = []
var _patterns: Dictionary = {}


func _init(schema: Dictionary) -> void:
	_root = schema


## Validate value against a named definition, or against the document root when
## def_name is empty. Returns an array of {path, message}; empty means valid.
func validate_def(def_name: String, value: Variant) -> Array:
	_errors = []
	if def_name == "":
		_check(value, _root, "", 0)
		return _errors
	var defs: Dictionary = _root.get("$defs", {})
	if not defs.has(def_name):
		_errors.append({"path": "", "message": "schema has no definition '%s'" % def_name})
		return _errors
	_check(value, defs[def_name], "", 0)
	return _errors


func has_def(def_name: String) -> bool:
	return _root.get("$defs", {}).has(def_name)


func _check(value: Variant, schema: Dictionary, path: String, depth: int) -> void:
	if _errors.size() >= MAX_ERRORS:
		return
	if depth > MAX_DEPTH:
		_fail(path, "schema nests deeper than %d" % MAX_DEPTH)
		return
	for key in schema.keys():
		if not KNOWN_KEYWORDS.has(key):
			_fail(path, "schema keyword '%s' is not implemented by SchemaCheck" % key)
			return
	if schema.has("$ref"):
		var target: Dictionary = _resolve(String(schema["$ref"]))
		if target.is_empty():
			_fail(path, "unresolvable $ref %s" % schema["$ref"])
			return
		_check(value, target, path, depth + 1)
		return
	if schema.has("allOf"):
		for sub in schema["allOf"]:
			_check(value, sub, path, depth + 1)
	if schema.has("anyOf") and not _matches_any(value, schema["anyOf"], path, depth):
		_fail(path, "must match at least one of %d shapes" % schema["anyOf"].size())
	if schema.has("oneOf") and _count_matching(value, schema["oneOf"], path, depth) != 1:
		_fail(path, "must match exactly one of %d shapes" % schema["oneOf"].size())
	if schema.has("const") and not _same(value, schema["const"]):
		_fail(path, "must equal %s, got %s" % [_show(schema["const"]), _show(value)])
	if schema.has("enum"):
		var ok := false
		for option in schema["enum"]:
			if _same(value, option):
				ok = true
				break
		if not ok:
			_fail(path, "must be one of %s, got %s" % [_show(schema["enum"]), _show(value)])
	if schema.has("type") and not _type_ok(value, schema["type"]):
		_fail(path, "must be %s, got %s" % [_show(schema["type"]), _kind(value)])
	if value is Dictionary:
		_check_object(value, schema, path, depth)
	elif value is Array:
		_check_array(value, schema, path, depth)
	elif value is String:
		if schema.has("pattern") and not _matches(String(schema["pattern"]), value):
			_fail(path, "must match %s, got \"%s\"" % [schema["pattern"], value])
	elif value is int:
		if schema.has("minimum") and value < int(schema["minimum"]):
			_fail(path, "must be >= %d, got %d" % [int(schema["minimum"]), value])
		if schema.has("maximum") and value > int(schema["maximum"]):
			_fail(path, "must be <= %d, got %d" % [int(schema["maximum"]), value])


## A combinator tests a subschema without leaving its errors behind, so the
## error list is saved and restored around each attempt.
func _matches_any(value: Variant, schemas: Array, path: String, depth: int) -> bool:
	var saved := _errors.duplicate()
	for sub in schemas:
		_errors = []
		_check(value, sub, path, depth + 1)
		if _errors.is_empty():
			_errors = saved
			return true
	_errors = saved
	return false


func _count_matching(value: Variant, schemas: Array, path: String, depth: int) -> int:
	var saved := _errors.duplicate()
	var count := 0
	for sub in schemas:
		_errors = []
		_check(value, sub, path, depth + 1)
		if _errors.is_empty():
			count += 1
	_errors = saved
	return count


func _check_object(value: Dictionary, schema: Dictionary, path: String, depth: int) -> void:
	var props: Dictionary = schema.get("properties", {})
	var patterns: Dictionary = schema.get("patternProperties", {})
	var additional: Variant = schema.get("additionalProperties", true)
	for name in schema.get("required", []):
		if not value.has(name):
			_fail(_join(path, String(name)), "required field is missing")
	for raw_key in value.keys():
		var key := String(raw_key)
		var child_path := _join(path, key)
		var covered := false
		if props.has(key):
			_check(value[raw_key], props[key], child_path, depth + 1)
			covered = true
		for pattern in patterns.keys():
			if _matches(String(pattern), key):
				_check(value[raw_key], patterns[pattern], child_path, depth + 1)
				covered = true
		if covered:
			continue
		if additional is bool:
			if not additional:
				_fail(child_path, "field is not allowed here")
		elif additional is Dictionary:
			_check(value[raw_key], additional, child_path, depth + 1)


func _check_array(value: Array, schema: Dictionary, path: String, depth: int) -> void:
	if schema.has("minItems") and value.size() < int(schema["minItems"]):
		_fail(path, "needs at least %d items, has %d" % [int(schema["minItems"]), value.size()])
	if schema.has("maxItems") and value.size() > int(schema["maxItems"]):
		_fail(path, "allows at most %d items, has %d" % [int(schema["maxItems"]), value.size()])
	if schema.has("items"):
		var item_schema: Dictionary = schema["items"]
		for i in value.size():
			_check(value[i], item_schema, "%s[%d]" % [path, i], depth + 1)


func _resolve(ref: String) -> Dictionary:
	if not ref.begins_with("#/"):
		return {}
	var node: Variant = _root
	for part in ref.substr(2).split("/"):
		if not (node is Dictionary) or not node.has(part):
			return {}
		node = node[part]
	return node if node is Dictionary else {}


func _type_ok(value: Variant, declared: Variant) -> bool:
	var types: Array = declared if declared is Array else [declared]
	for type_name in types:
		if _kind_matches(value, String(type_name)):
			return true
	return false


func _kind_matches(value: Variant, type_name: String) -> bool:
	match type_name:
		"integer":
			return typeof(value) == TYPE_INT
		"number":
			return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
		"string":
			return typeof(value) == TYPE_STRING or typeof(value) == TYPE_STRING_NAME
		"boolean":
			return typeof(value) == TYPE_BOOL
		"object":
			return typeof(value) == TYPE_DICTIONARY
		"array":
			return typeof(value) == TYPE_ARRAY
		"null":
			return value == null
		_:
			return false


func _same(a: Variant, b: Variant) -> bool:
	var a_num := typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT
	var b_num := typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT
	if a_num and b_num:
		return a == b
	if typeof(a) != typeof(b):
		return false
	return a == b


func _matches(pattern: String, text: String) -> bool:
	var regex: RegEx = _patterns.get(pattern)
	if regex == null:
		regex = RegEx.new()
		if regex.compile(pattern) != OK:
			return false
		_patterns[pattern] = regex
	return regex.search(text) != null


func _kind(value: Variant) -> String:
	match typeof(value):
		TYPE_INT:
			return "integer %d" % value
		TYPE_FLOAT:
			return "number %f" % value
		TYPE_STRING, TYPE_STRING_NAME:
			return "string \"%s\"" % String(value)
		TYPE_BOOL:
			return "boolean %s" % str(value)
		TYPE_DICTIONARY:
			return "object"
		TYPE_ARRAY:
			return "array of %d" % value.size()
		TYPE_NIL:
			return "null"
		_:
			return "value"


func _show(value: Variant) -> String:
	if value is Array:
		var parts: Array = []
		for item in value:
			parts.append(_show(item))
		return "[" + ", ".join(parts) + "]"
	if value is Dictionary:
		return "object"
	if value is String or value is StringName:
		return "\"%s\"" % String(value)
	return str(value)


func _join(path: String, key: String) -> String:
	return key if path == "" else "%s.%s" % [path, key]


func _fail(path: String, message: String) -> void:
	if _errors.size() >= MAX_ERRORS:
		return
	_errors.append({"path": path, "message": message})
