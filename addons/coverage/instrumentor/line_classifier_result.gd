class_name InstrumentationLineClassifierResult
extends RefCounted
## Output of [InstrumentationLineClassifier]. Either [member error] is set and the
## arrays are empty, or [member error] is null and every original line is in
## exactly one of [member executable_lines] and [member skipped_lines].

var error: InstrumentationError
## One classification per original line: the element at index 0 is line 1. The
## values are the constants of [InstrumentationLineClassifier].
var classifications: PackedStringArray
## Executable lines (1-based), ascending.
var executable_lines: Array[int]
## Non-executable and structural lines (1-based), ascending.
var skipped_lines: Array[int]
