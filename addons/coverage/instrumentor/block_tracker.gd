class_name InstrumentationBlockTracker
extends RefCounted
## Walks the original source once and records, for every line, which scope it is
## in and which logical statement it belongs to.
##
## It decides nothing about classification. The line classifier and the function
## metadata extraction read its [InstrumentationLineState] array. The scope kinds
## are described in [InstrumentationBlockScope].
##
## [b]Refusals.[/b] When the structure cannot be proven, the whole file is refused
## (Contract §4.1, §4.2, §15). This does not depend on the configuration.
##
## UNSUPPORTED_SYNTAX, valid GDScript that the tracker does not follow:
## [br]- a bracket still open at the end of a logical line
## [br]- a string that spans several lines
## [br]- a compound statement or lambda with its body on the header's line
## [br]- a function without a body (`@abstract func`)
##
## INVALID_SOURCE, malformed source:
## [br]- tabs and spaces mixed for indentation, in one line or across the file
## [br]- a dedent that matches no open block, or an indent that no header opens
## [br]- a block header with no indented body
## [br]- a string that is never closed
## [br]- a closing bracket with no opener
##
## `match` with its patterns, and properties with accessors, are not refused here,
## also when a pattern or accessor has its body on the same line. They are
## classification errors (Contract §4.2, §8), so the line classifier refuses them.
## Until it has run, a result without an error does not mean the file is supported.
##
## When a file has several errors, the one on the lowest line is returned. Two
## errors on the same line are returned in a fixed order.

const REASON_BRACKET_CONTINUATION := "bracket continuation is not supported"
const REASON_MULTI_LINE_STRING := "multi-line string is not supported"
const REASON_ONE_LINE_COMPOUND := "compound statement on one line is not supported"
const REASON_ONE_LINE_LAMBDA := "one-line lambda is not supported"
const REASON_INCOMPLETE_FUNCTION := "function without a name and a body is not supported"
const REASON_MIXED_INDENTATION := "mixed tab and space indentation"
const REASON_BAD_DEDENT := "dedent does not match any open block"
const REASON_UNEXPECTED_INDENT := "unexpected indent"
const REASON_MISSING_BODY := "expected an indented block after the header"
const REASON_UNTERMINATED_STRING := "unterminated string literal"
const REASON_UNMATCHED_BRACKET := "closing bracket with no opener"

## Reasons returned as UNSUPPORTED_SYNTAX. Every other one is INVALID_SOURCE.
const UNSUPPORTED_REASONS: Array[String] = [
	REASON_BRACKET_CONTINUATION,
	REASON_MULTI_LINE_STRING,
	REASON_ONE_LINE_COMPOUND,
	REASON_ONE_LINE_LAMBDA,
	REASON_INCOMPLETE_FUNCTION,
]

## Indentation of a scope whose body has not started yet.
const UNKNOWN_INDENT := -1

var _lines: PackedStringArray
var _script_path: String
var _states: Array[InstrumentationLineState] = []
var _error: InstrumentationError
# Open scopes, outermost first, and the indentation of each one's body.
var _scopes: Array[InstrumentationBlockScope] = []
var _indents: Array[int] = []
# The character the file indents with, or "" until the first indented statement.
var _indent_character: String = ""


func _init(lines: PackedStringArray, script_path: String) -> void:
	_lines = lines
	_script_path = script_path
	_scopes.append(InstrumentationBlockScope.new(InstrumentationBlockScope.Kind.TOP_LEVEL))
	_indents.append(0)


## Tracks the source of [param request]. Does not read its configuration, which
## must already be validated (Contract §3.3, §8).
static func track(request: InstrumentationRequest) -> InstrumentationBlockTrackerResult:
	return new(split_lines(request.source), request.script_path).run()


## Splits on "\n" and strips one trailing "\r" per line. A final "\n" ends the
## last line and does not start an empty one (Contract §9.1).
static func split_lines(source: String) -> PackedStringArray:
	var lines := source.trim_suffix("\n").split("\n")
	for index in lines.size():
		lines[index] = lines[index].trim_suffix("\r")
	return lines


## Walks the lines given to the constructor. Call it once; use [method track]
## unless the lines are already split.
func run() -> InstrumentationBlockTrackerResult:
	var index := 0
	while index < _lines.size() and _error == null:
		index = _read_statement(index)
	if _error == null and _indents[-1] == UNKNOWN_INDENT:
		_fail(REASON_MISSING_BODY, _scopes[-1].start_line)

	var result := InstrumentationBlockTrackerResult.new()
	result.error = _error
	if _error == null:
		result.source_lines = _lines
		result.line_states = _states
	return result


# Reads one logical statement, or one blank or comment line, starting at the
# 0-based `index`. Returns the index after it.
func _read_statement(index: int) -> int:
	var statement := InstrumentationLogicalStatement.new()
	var first_state := _states.size()
	while index < _lines.size():
		var lexer := InstrumentationLineLexer.new(_lines[index])
		index += 1
		if lexer.has_code():
			if statement.is_empty() and not _enter_block(index):
				return index
			statement.append(
				lexer.code.trim_suffix("\\") if lexer.is_continued else lexer.code, index
			)
			for scope in _scopes:
				scope.end_line = index
		var statement_line := index if statement.is_empty() else statement.first_line
		_states.append(
			InstrumentationLineState.new(index, lexer.code, _current_scope(), statement_line)
		)
		if not lexer.open_string.is_empty():
			_fail_open_string(index, lexer.open_string)
			break
		# After a backslash, Godot skips blank and comment lines and continues the
		# statement on the next line with code.
		if statement.is_empty() or (lexer.has_code() and not lexer.is_continued):
			break

	if not statement.is_empty():
		_check_statement(statement)
		if _error == null:
			_open_scope(statement, _states[first_state])
	return index


# Opens or closes blocks for a statement that starts on `line` (1-based).
# Returns false when the indentation is refused.
func _enter_block(line: int) -> bool:
	var text := _lines[line - 1]
	var indentation := text.left(text.length() - text.lstrip(" \t").length())
	var indent := indentation.length()
	if indent > 0 and _indent_character.is_empty():
		_indent_character = indentation[0]
	if indentation != _indent_character.repeat(indent):
		return _fail(REASON_MIXED_INDENTATION, line)

	if _indents[-1] == UNKNOWN_INDENT:
		if indent <= _indents[-2]:
			return _fail(REASON_MISSING_BODY, _scopes[-1].start_line)
		_indents[-1] = indent
	if indent > _indents[-1]:
		return _fail(REASON_UNEXPECTED_INDENT, line)
	while indent < _indents[-1]:
		_scopes.pop_back()
		_indents.pop_back()
	if indent != _indents[-1]:
		return _fail(REASON_BAD_DEDENT, line)
	return true


func _check_statement(statement: InstrumentationLogicalStatement) -> void:
	# After a string error the end of the statement is unknown, so a bracket or a
	# function header that looks unfinished proves nothing.
	var is_complete := _error == null
	_fail_at(REASON_UNMATCHED_BRACKET, statement.unmatched_bracket_line)
	if is_complete:
		_fail_at(REASON_BRACKET_CONTINUATION, statement.open_bracket_line())
	_fail_at(REASON_ONE_LINE_COMPOUND, statement.one_line_compound_line())
	_fail_at(REASON_ONE_LINE_LAMBDA, statement.one_line_lambda_line())
	if is_complete and statement.open_bracket_line() == 0 and statement.is_incomplete_function():
		_fail(REASON_INCOMPLETE_FUNCTION, statement.first_line)


func _open_scope(
	statement: InstrumentationLogicalStatement, header: InstrumentationLineState
) -> void:
	var scope := statement.create_opened_scope(_current_scope().class_names)
	if scope == null:
		return
	header.opened_scope = scope
	_scopes.append(scope)
	_indents.append(UNKNOWN_INDENT)


# Innermost scope that is not a generic block.
func _current_scope() -> InstrumentationBlockScope:
	var index := _scopes.size() - 1
	while _scopes[index].kind == InstrumentationBlockScope.Kind.BLOCK:
		index -= 1
	return _scopes[index]


# A string open at the end of `line` either spans several lines, which is valid
# GDScript for every quote style, or is never closed.
func _fail_open_string(line: int, delimiter: String) -> void:
	if InstrumentationLineLexer.is_closed_later(_lines, line, delimiter):
		_fail(REASON_MULTI_LINE_STRING, line)
	else:
		_fail(REASON_UNTERMINATED_STRING, line)


# Reports an error found by a statement check, where line 0 means none.
func _fail_at(reason: String, line: int) -> void:
	if line > 0:
		_fail(reason, line)


# Keeps the error on the lowest line, or the first one found on the same line.
# Always returns false, for use as a failed check's result.
func _fail(reason: String, line: int) -> bool:
	if _error == null or line < _error.original_line:
		var status := InstrumentationError.InstrumentationStatus.INVALID_SOURCE
		if UNSUPPORTED_REASONS.has(reason):
			status = InstrumentationError.InstrumentationStatus.UNSUPPORTED_SYNTAX
		_error = InstrumentationError.new(status, _script_path, reason, line)
	return false
