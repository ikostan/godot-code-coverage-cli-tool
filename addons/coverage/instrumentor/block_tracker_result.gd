class_name InstrumentationBlockTrackerResult
extends RefCounted
## Output of [InstrumentationBlockTracker]. Either [member error] is set and both
## arrays are empty, or [member error] is null and the arrays have one element
## per original line.

var error: InstrumentationError
## Original lines without line endings (Contract §9.1).
var source_lines: PackedStringArray
var line_states: Array[InstrumentationLineState]
