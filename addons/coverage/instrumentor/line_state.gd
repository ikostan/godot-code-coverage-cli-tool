class_name InstrumentationLineState
extends RefCounted
## What [InstrumentationBlockTracker] knows about one original source line.

## 1-based line number.
var original_line: int
## The line without its comment and with the contents of every string replaced
## by spaces, so columns still match the original line. A continued line keeps
## its final backslash.
var code: String
## Innermost scope the line is in, never a BLOCK: a line under `if` in a
## function has the function's scope. A header line is in the scope around it,
## not in the one it opens. A blank or comment line has the scope of the
## statement before it, or the scope that statement opens.
var scope: InstrumentationBlockScope
## The scope whose header starts on this line, of any kind including BLOCK, or
## null.
var opened_scope: InstrumentationBlockScope
## First line of the logical statement this line belongs to. A blank or comment
## line outside a continued statement is its own statement.
var statement_line: int


func _init(
	line_number: int, line_code: String, line_scope: InstrumentationBlockScope, first_line: int
) -> void:
	original_line = line_number
	code = line_code
	scope = line_scope
	statement_line = first_line


## True when a backslash on an earlier line continues the statement here.
func is_continuation() -> bool:
	return statement_line != original_line
