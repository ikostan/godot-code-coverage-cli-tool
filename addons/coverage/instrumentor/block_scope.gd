class_name InstrumentationBlockScope
extends RefCounted
## One indented region of the original source, found by
## [InstrumentationBlockTracker].

enum Kind {
	## The file itself.
	TOP_LEVEL,
	## Body of an inner `class`.
	CLASS,
	## Body of a named `func`.
	FUNC,
	## Body of a named `static func`.
	STATIC_FUNC,
	## Body of an anonymous or named lambda.
	LAMBDA,
	## Any other indented block: if / elif / else / for / while / match and its
	## patterns, and property accessors. The classifier refuses the last two.
	BLOCK,
}

var kind: Kind
## Class or function name. Empty for every other kind.
var name: String
## Names of the enclosing classes, outermost first. A CLASS scope includes its
## own name.
var class_names: PackedStringArray
## Header line (1-based). The top-level scope starts at line 1.
var start_line: int
## Last line of the scope that is neither blank nor a comment, including
## continuation lines and nested lambda bodies.
var end_line: int


func _init(
	scope_kind: Kind,
	scope_name: String = "",
	enclosing_classes: PackedStringArray = PackedStringArray(),
	first_line: int = 1,
	last_line: int = 1
) -> void:
	kind = scope_kind
	name = scope_name
	class_names = enclosing_classes.duplicate()
	if kind == Kind.CLASS:
		class_names.append(name)
	start_line = first_line
	end_line = last_line


## Nearest enclosing class name, or "" at top level.
func class_scope() -> String:
	return "" if class_names.is_empty() else class_names[-1]


## True inside a function or lambda body, where a statement can be added before
## another one. False directly in a class body or at top level.
func is_function_body() -> bool:
	return kind in [Kind.FUNC, Kind.STATIC_FUNC, Kind.LAMBDA]
