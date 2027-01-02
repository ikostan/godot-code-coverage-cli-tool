class_name AnalysisResult
extends RefCounted
## What [InstrumentationSourceAnalyzer] found in an accepted source. This is the
## interface that Epic #14 (transformer and hit-recorder injection) consumes.
##
## It is internal, not a Contract type, so it has no `contract_version`,
## `line_mappings`, `instrumented_source` or `hit_record_inserted`. Epic #14
## produces those.
##
## The arrays that are "per line" have one element per original line: the element
## at index 0 is line 1.

## [member InstrumentationRequest.script_path], unchanged.
var script_path: String
## Original lines without line endings (Contract §9.1).
var source_lines: PackedStringArray
## Per line: a classification constant of [InstrumentationLineClassifier].
var classifications: PackedStringArray
## Per line: the tracker state. Its scope tells a class body or the top level
## from a function or lambda body ([method InstrumentationBlockScope.is_function_body]),
## and its statement line marks the continuation lines of a statement.
var line_states: Array[InstrumentationLineState]
## Executable lines (1-based), ascending.
var executable_lines: Array[int]
## Non-executable and structural lines (1-based), ascending.
var skipped_lines: Array[int]
## Named functions and methods in source order. Empty when
## [member InstrumentationConfig.emit_function_metadata] is false.
var functions: Array[FunctionMetadata]
