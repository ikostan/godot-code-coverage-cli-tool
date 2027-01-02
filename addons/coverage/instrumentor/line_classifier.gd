class_name InstrumentationLineClassifier
extends RefCounted
## Gives every original line exactly one classification (Contract §4, Seed Corpus
## Specification, General classification rules).
##
## It reads the line states of [InstrumentationBlockTracker] and does not read the
## configuration, so `enable_instrumentation` and `include_non_executable` have no
## effect here.
##
## [br]- A blank or comment line is non-executable, also inside a continued
##   statement.
## [br]- Every other line after the first one of a continued statement is
##   structural.
## [br]- The first line has the classification of its statement. With several
##   simple statements on the line, it is executable if any of them is, otherwise
##   it has the classification of the first.
##
## [b]Refusals.[/b] The whole file is refused with UNSUPPORTED_SYNTAX for `match`,
## for a property with accessors (Contract §4.2), and for a statement outside a
## function that is not a declaration. INVALID_SOURCE only comes from the block
## tracker.
##
## This is not a full syntax check. Source that Godot rejects for another reason,
## such as `break` outside a loop, can still be classified. It never runs, so no
## coverage is reported for it.

## The classifications, as written in the metadata (Contract §6).
const EXECUTABLE := "executable"
const NON_EXECUTABLE := "non_executable"
const STRUCTURAL := "structural"

const REASON_MATCH := "match is not supported"
const REASON_ACCESSORS := "property with get or set accessors is not supported"
const REASON_UNRECOGNIZED := "unrecognized statement is not supported"

## Classification of a simple statement by its keyword. "" is a statement with only
## annotations. `var` and statements without a keyword are not in this table.
const BY_KEYWORD := {
	"": STRUCTURAL,
	"extends": STRUCTURAL,
	"class_name": STRUCTURAL,
	"class": STRUCTURAL,
	"func": STRUCTURAL,
	"if": STRUCTURAL,
	"elif": STRUCTURAL,
	"else": STRUCTURAL,
	"for": STRUCTURAL,
	"while": STRUCTURAL,
	"signal": NON_EXECUTABLE,
	"const": NON_EXECUTABLE,
	"enum": NON_EXECUTABLE,
}
## Block headers that are only allowed inside a function.
const CONTROL_FLOW: Array[String] = ["if", "elif", "else", "for", "while"]


## Classifies the lines of [param tracked]. An error of the block tracker is
## returned unchanged. Of several errors found here, the one on the lowest line is
## returned (Contract §8).
static func classify(
	tracked: InstrumentationBlockTrackerResult, script_path: String
) -> InstrumentationLineClassifierResult:
	var result := InstrumentationLineClassifierResult.new()
	result.error = tracked.error
	if result.error != null:
		return result

	var statements := _read_statements(tracked.line_states)
	var classifications := PackedStringArray()
	for state in tracked.line_states:
		var classification := NON_EXECUTABLE
		if state.is_continuation() and _has_code(state):
			classification = STRUCTURAL
		elif statements.has(state.original_line):
			var statement: InstrumentationLogicalStatement = statements[state.original_line]
			result.error = _find_error(statement, state, script_path)
			if result.error != null:
				return result
			classification = _classify_statement(statement, state)
		classifications.append(classification)

	result.classifications = classifications
	for index in classifications.size():
		if classifications[index] == EXECUTABLE:
			result.executable_lines.append(index + 1)
		else:
			result.skipped_lines.append(index + 1)
	return result


# First line -> InstrumentationLogicalStatement, for every statement with code.
static func _read_statements(states: Array[InstrumentationLineState]) -> Dictionary:
	var statements := {}
	for state in states:
		if not _has_code(state):
			continue
		if not statements.has(state.statement_line):
			statements[state.statement_line] = InstrumentationLogicalStatement.new()
		statements[state.statement_line].append(state.code.trim_suffix("\\"), state.original_line)
	return statements


static func _find_error(
	statement: InstrumentationLogicalStatement, state: InstrumentationLineState, script_path: String
) -> InstrumentationError:
	var opens_lambda := _opens(state, InstrumentationBlockScope.Kind.LAMBDA)
	for start in statement.simple_statement_starts():
		var reason := (
			_find_lambda_refusal(statement, start, state)
			if opens_lambda
			else _find_refusal(statement, start, state)
		)
		if not reason.is_empty():
			return InstrumentationError.new(
				InstrumentationError.InstrumentationStatus.UNSUPPORTED_SYNTAX,
				script_path,
				reason,
				statement.keyword_line_at(start)
			)
	return null


# As _find_refusal, for a statement that opens a lambda. The lambda's colon looks
# like the one of accessors, so only the kind of statement is checked: outside a
# function it must be a declaration.
static func _find_lambda_refusal(
	statement: InstrumentationLogicalStatement, start: int, state: InstrumentationLineState
) -> String:
	var keyword := statement.keyword_at(start)
	var is_declaration := keyword == "var" or BY_KEYWORD.has(keyword)
	return "" if state.scope.is_function_body() or is_declaration else REASON_UNRECOGNIZED


# Returns the reason to refuse the simple statement at `start`, or "".
static func _find_refusal(
	statement: InstrumentationLogicalStatement, start: int, state: InstrumentationLineState
) -> String:
	var keyword := statement.keyword_at(start)
	if keyword == "match":
		return REASON_MATCH
	if keyword == "var":
		return REASON_ACCESSORS if statement.has_accessors(start) else ""
	var is_in_function := state.scope.is_function_body()
	var is_allowed := true
	if CONTROL_FLOW.has(keyword):
		is_allowed = is_in_function
	elif not BY_KEYWORD.has(keyword):
		# What is left is a statement that runs, or a filler. It opens no block, and
		# only a filler can be outside a function.
		is_allowed = (
			not _opens(state, InstrumentationBlockScope.Kind.BLOCK)
			and (is_in_function or statement.is_filler(start))
		)
	return "" if is_allowed else REASON_UNRECOGNIZED


# Only valid when _find_error found nothing.
static func _classify_statement(
	statement: InstrumentationLogicalStatement, state: InstrumentationLineState
) -> String:
	# Also when the lambda is the initializer of a declaration.
	if _opens(state, InstrumentationBlockScope.Kind.LAMBDA):
		return STRUCTURAL
	var first := ""
	for start in statement.simple_statement_starts():
		var classification := _classify_simple_statement(statement, start, state)
		if classification == EXECUTABLE:
			return EXECUTABLE
		if first.is_empty():
			first = classification
	# A line with only a semicolon or a backslash has no statement.
	return NON_EXECUTABLE if first.is_empty() else first


static func _classify_simple_statement(
	statement: InstrumentationLogicalStatement, start: int, state: InstrumentationLineState
) -> String:
	var keyword := statement.keyword_at(start)
	if BY_KEYWORD.has(keyword):
		return BY_KEYWORD[keyword]
	if keyword == "var":
		return EXECUTABLE if statement.has_initializer(start) else NON_EXECUTABLE
	return EXECUTABLE if state.scope.is_function_body() else NON_EXECUTABLE


static func _opens(state: InstrumentationLineState, kind: InstrumentationBlockScope.Kind) -> bool:
	return state.opened_scope != null and state.opened_scope.kind == kind


static func _has_code(state: InstrumentationLineState) -> bool:
	return not state.code.strip_edges().is_empty()
