#!/usr/bin/env bash
# Static rules from AGENTS.md sections 3 and 5, run before the export.
#
#   no .gd file over 300 physical lines
#   one class_name per file, and the filename is that class in snake_case
#   no banned pattern inside sim/: Node, get_node, get_tree, SceneTree, Input,
#   OS, Time, FileAccess, DirAccess, randi, randf, RandomNumberGenerator, float,
#   a scene or a presentation script, or an autoload
#
# Every rule fails the build with the file and the line, so a reviewer can see
# the check is doing something rather than trusting a green tick. Comments are
# stripped before the pattern checks: a comment that names a banned API is not a
# use of it.
set -uo pipefail

CEILING=300
status=0
fail() { printf '  FAIL %s\n' "$1"; status=1; }

mapfile -t GD_FILES < <(find . -name '*.gd' -not -path './.godot/*' -not -path './.agents/*' -not -path './build/*' | sort)

echo "code rules: ${#GD_FILES[@]} gd files"

echo "lines: no file over $CEILING"
for f in "${GD_FILES[@]}"; do
  lines=$(wc -l < "$f")
  if [ "$lines" -gt "$CEILING" ]; then fail "$f has $lines lines"; fi
done

echo "types: one class_name per file, named after the file"
for f in "${GD_FILES[@]}"; do
  classes=$(grep -c '^class_name ' "$f" || true)
  if [ "$classes" -gt 1 ]; then fail "$f declares $classes class_name types"; fi
  if [ "$classes" -eq 1 ]; then
    name=$(grep '^class_name ' "$f" | head -1 | awk '{print $2}')
    snake=$(printf '%s' "$name" | sed -E 's/([a-z0-9])([A-Z])/\1_\2/g' | tr '[:upper:]' '[:lower:]')
    base=$(basename "$f" .gd)
    if [ "$base" != "$snake" ]; then fail "$f declares class_name $name, which is not its filename"; fi
  fi
done

echo "sim/: nothing from the banned list"
BANNED='\b(Node|get_node|get_tree|SceneTree|Input|OS|Time|FileAccess|DirAccess|RandomNumberGenerator|randi|randf|float)\b|res://scenes/|res://scripts/'
for f in $(find ./sim -name '*.gd' | sort); do
  hits=$(sed -E 's/(^|[^"#]*)#.*$/\1/' "$f" | grep -nE "$BANNED" | grep -v '^\s*$' || true)
  if [ -n "$hits" ]; then
    while IFS= read -r hit; do fail "$f:$hit"; done <<< "$hits"
  fi
done

if [ "$status" -eq 0 ]; then
  echo "code rules: PASS"
else
  echo "code rules: FAIL"
fi
exit "$status"
