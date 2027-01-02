class_name FunctionMetadata
extends RefCounted
## One named function or method of the original source (Contract §7).

var name: String
## Header line (1-based).
var start_line: int
## Last line of the function that is neither blank nor a comment.
var end_line: int
## Nearest enclosing class name, or "" at top level.
var class_scope: String
## True for a function declared `static`.
var is_static: bool
