class_name Refusals
extends RefCounted
## Where a content refusal is announced. Production prints it, because a world that
## will not load must say why in the log the operator reads.
##
## Tests capture it instead, and count it, because a suite that refuses six worlds on
## purpose otherwise puts six "content refused" lines in the CI log that look exactly
## like the failures they are testing for. A log where expected refusals are
## indistinguishable from real ones is a log people stop reading, and tonight's lesson
## is what happens to checks nobody reads.
##
## The count is kept so a run can say how many it captured: quiet is not absent, and
## the difference has to be visible in one line per suite.

static var quiet := false
static var count := 0


static func note(lines: Array) -> void:
	count += 1
	if quiet:
		return
	for line in lines:
		push_error(String(line))
