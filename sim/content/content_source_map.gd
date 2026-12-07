class_name ContentSourceMap
extends RefCounted
## Turns a schema path like "payload[3].traits[0]" into a line in the file the
## record came from, so a validation failure names file and line instead of a
## JSON pointer nobody can act on.
##
## Record spans are found by walking the raw text with a brace counter that
## respects strings and escapes, not by searching for ids: ids are content, and a
## nested object may hold its own. Field lines are found inside the record's own
## span, so two records with the same field name never collide.

var _text: Dictionary = {}
var _spans: Dictionary = {}


func add_file(rel: String, text: String) -> void:
	_text[rel] = text
	_spans[rel] = payload_spans(text)


func line_of(rel: String, path: String) -> int:
	var index := 0
	var rest := path
	if path.begins_with("payload["):
		var close := path.find("]")
		index = int(path.substr(8, close - 8))
		rest = path.substr(close + 2) if path.length() > close + 2 else ""
	elif path.begins_with("payload."):
		rest = path.substr(8)
	elif path == "payload":
		rest = ""
	var line := span_line(rel, index)
	if rest != "":
		var field := rest.split(".")[0].split("[")[0]
		var found := _field_line(rel, index, field)
		if found > 0:
			line = found
	return line


## A validator path is relative to the payload; line_of wants the payload prefix,
## and a bare "payload" when the problem is the object itself.
static func payload_path(path: String) -> String:
	return "payload" if path == "" else "payload." + path


func span_line(rel: String, index: int) -> int:
	var spans: Array = _spans.get(rel, [])
	if index < 0 or index >= spans.size():
		return 1
	return int(spans[index]["line"])


## Start and end offsets of each payload element, found by walking the text.
func payload_spans(text: String) -> Array:
	var key := text.find("\"payload\"")
	if key < 0:
		return []
	var i := text.find(":", key) + 1
	while i < text.length() and (text[i] == " " or text[i] == "\n" or text[i] == "\t" or text[i] == "\r"):
		i += 1
	if i >= text.length():
		return []
	if text[i] == "{":
		return [{"start": i, "end": _match_end(text, i), "line": _line_at(text, i)}]
	if text[i] != "[":
		return []
	var spans: Array = []
	var depth := 0
	var in_string := false
	var escaped := false
	var j := i
	while j < text.length():
		var ch := text[j]
		if in_string:
			if escaped:
				escaped = false
			elif ch == "\\":
				escaped = true
			elif ch == "\"":
				in_string = false
			j += 1
			continue
		if ch == "\"":
			in_string = true
		elif ch == "[":
			depth += 1
		elif ch == "]":
			depth -= 1
			if depth == 0:
				break
		elif ch == "{" and depth == 1:
			var stop := _match_end(text, j)
			spans.append({"start": j, "end": stop, "line": _line_at(text, j)})
			j = stop + 1
			continue
		j += 1
	return spans


func _field_line(rel: String, index: int, field: String) -> int:
	var spans: Array = _spans.get(rel, [])
	if index < 0 or index >= spans.size():
		return 0
	var text := String(_text[rel])
	var start := int(spans[index]["start"])
	var end := int(spans[index]["end"])
	var needle := "\"%s\"" % field
	var at := text.find(needle, start)
	if at < 0 or at > end:
		return 0
	return _line_at(text, at)


func _match_end(text: String, start: int) -> int:
	var depth := 0
	var in_string := false
	var escaped := false
	var j := start
	while j < text.length():
		var ch := text[j]
		if in_string:
			if escaped:
				escaped = false
			elif ch == "\\":
				escaped = true
			elif ch == "\"":
				in_string = false
		elif ch == "\"":
			in_string = true
		elif ch == "{" or ch == "[":
			depth += 1
		elif ch == "}" or ch == "]":
			depth -= 1
			if depth == 0:
				return j
		j += 1
	return text.length() - 1


func _line_at(text: String, index: int) -> int:
	var line := 1
	var stop := mini(index, text.length())
	for i in stop:
		if text[i] == "\n":
			line += 1
	return line
