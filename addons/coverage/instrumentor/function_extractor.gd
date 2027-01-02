class_name InstrumentationFunctionExtractor
extends RefCounted
## Lists the named functions and methods of a tracked source (Contract §3.4, §7,
## Seed Corpus Specification, FunctionMetadata rules).
##
## It reads the scopes that [InstrumentationBlockTracker] opened and parses
## nothing itself. A function header that the tracker cannot follow refuses the
## whole file there, so no function is left out silently.
##
## [br]- `start_line` is the header line. An annotation on its own line above the
##   header is not part of the function.
## [br]- `end_line` is the last physical line inside the function that is neither
##   blank nor a comment, including continuation lines and nested lambda bodies.
## [br]- `class_scope` is the name of the nearest enclosing class, not a dotted
##   path, or "" at top level.
## [br]- `is_static` is true only for a function declared `static`.
##
## Lambdas are never listed, whether they have a name or not.


## Returns the functions of [param tracked] in source order, which is ascending
## `start_line`. Returns an empty array when
## [member InstrumentationConfig.emit_function_metadata] is false.
## [param tracked] should have no error: a refused file has no line states.
static func extract(
	tracked: InstrumentationBlockTrackerResult, config: InstrumentationConfig
) -> Array[FunctionMetadata]:
	var functions: Array[FunctionMetadata] = []
	if not config.emit_function_metadata:
		return functions
	for state in tracked.line_states:
		var scope := state.opened_scope
		if scope != null and _is_named_function(scope):
			functions.append(_describe(scope))
	return functions


static func _is_named_function(scope: InstrumentationBlockScope) -> bool:
	return (
		scope.kind
		in [InstrumentationBlockScope.Kind.FUNC, InstrumentationBlockScope.Kind.STATIC_FUNC]
	)


static func _describe(scope: InstrumentationBlockScope) -> FunctionMetadata:
	var metadata := FunctionMetadata.new()
	metadata.name = scope.name
	metadata.start_line = scope.start_line
	metadata.end_line = scope.end_line
	metadata.class_scope = scope.class_scope()
	metadata.is_static = scope.kind == InstrumentationBlockScope.Kind.STATIC_FUNC
	return metadata
