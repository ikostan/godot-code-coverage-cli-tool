extends GutTest

# Per-line state of the block tracker (#11), Instrumentation Contract v1.6 §9.1
# and the line maps of the Seed Corpus Specification. The refusals are in
# test_block_tracker_errors.gd.

const CORPUS_DIR = "res://tests/corpus"

# One character per original line, restated by hand from the specification.
# T top level, C class body, F func, S static func, L lambda.
const SCOPES = {
	"basic_statements": "TTTTTTTFFF",
	"control_flow": "TTTFFFFFF",
	"multiline": "TTTFFF",
	"lambdas": "TTTFLFF",
	"static_init": "TTTTTSSTF",
	"typed_annotations": "TTTTTF",
	"class_level": "TTTCCCFFTF",
	"autoload_style": "TTTTTF",
	"await_coroutines": "TTTFF",
	"disabled_instrumentation": "TTTTTTTFFF",
}

# The scope that each line opens: the letters above, B for a generic block and
# "." for none.
const OPENED = {
	"basic_statements": "......F...",
	"control_flow": "..FB.B.B.",
	"multiline": "..F...",
	"lambdas": "..FL...",
	"static_init": "....S..F.",
	"typed_annotations": "....F.",
	"class_level": "..C..F..F.",
	"autoload_style": "....F.",
	"await_coroutines": "..F..",
	"disabled_instrumentation": "......F...",
}

# Entry -> continuation lines. Every other entry has none.
const CONTINUATIONS = {"multiline": [5]}

const KIND_LETTERS = {
	InstrumentationBlockScope.Kind.TOP_LEVEL: "T",
	InstrumentationBlockScope.Kind.CLASS: "C",
	InstrumentationBlockScope.Kind.FUNC: "F",
	InstrumentationBlockScope.Kind.STATIC_FUNC: "S",
	InstrumentationBlockScope.Kind.LAMBDA: "L",
	InstrumentationBlockScope.Kind.BLOCK: "B",
}

# [source, expected lines]
var split_cases = [
	["a\nb", ["a", "b"]],
	["a\nb\n", ["a", "b"]],
	["a\n\n", ["a", ""]],
	["a\r\nb\r\n", ["a", "b"]],
	["a\r\r\n", ["a\r"]],
	["\n", [""]],
	["", [""]],
]

# [source, expected scope letters, expected opened letters]
var structure_cases = [
	# Nested blocks close together.
	["func f():\n\tfor i in 3:\n\t\twhile i:\n\t\t\ti -= 1\nvar a\n", "TFFFT", "FBB.."],
	# The type hint of a loop variable is not the block's colon.
	["func f():\n\tfor i: int in [1]:\n\t\tprint(i)\n", "TFF", "FB."],
	# A lambda in a lambda, in a class variable.
	["var f = func():\n\treturn func(a) -> int:\n\t\treturn a\nvar b\n", "TLLT", "LL.."],
	# A named lambda, and a parameter and return type with colons and brackets.
	["func f():\n\tvar g = func h(a: int = 1) -> Array[int]:\n\t\treturn [a]\n", "TFL", "FL."],
	# Annotations before a declaration.
	['@rpc("any_peer", "call_local") func f():\n\tpass\n', "TF", "F."],
	["@warning_ignore_start('x')\n@abstract class A:\n\tvar a\n", "TTC", ".C."],
	["class A extends Node:\n\tstatic func f():\n\t\tpass\n", "TCS", "CS."],
	# match and property accessors are generic blocks. The classifier refuses them.
	["func f(a):\n\tmatch a:\n\t\t1:\n\t\t\tpass\n", "TFFF", "FBB."],
	["var a: int:\n\tget:\n\t\treturn 1\n\tset(v):\n\t\ta = v\n", "TTTTT", "BB.B."],
	# Blank and comment lines keep the open scope, whatever their indentation.
	["func f():\n# a\n\n\tpass\n  # b\n \t # c\n\tpass\n", "TFFFFFF", "F......"],
	# Spaces are fine as long as the file uses nothing else.
	["class A:\n  func f():\n    pass\n  var a\n", "TCFC", "CF.."],
	# Words that only contain a keyword.
	["var iffy = 1\nvar funcs = {1: 2}\nclass_name Classy\n", "TTT", "..."],
	# With the body on the same line they open nothing. The classifier still sees
	# the `match` or property header above them.
	["func f(a):\n\tmatch a:\n\t\t1: return 1\n\t\t_: return 2\n", "TFFF", "FB.."],
	["var a: int:\n\tget: return 1\n\tset(v): a = v\n", "TTT", "B.."],
	# A node named like a keyword is not a lambda.
	["func f():\n\tvar a = {$func: 1, %func: 2, $A/func: 3}\n", "TF", "F."],
	["func f():\n\tvar a = $func; var b: int = 1\n", "TF", "F."],
	["func f(b):\n\tvar a = {$func in (b): 1, %func if (b) else 2: 3}\n", "TF", "F."],
	# A lambda after an operator that also starts a node path.
	['var a = "%s" % func():\n\treturn 1\n', "TL", "L."],
	["func f():\n\tvar a = str($func) if {1: 2} else 3\n", "TF", "F."],
	["var a = 1;\n", "T", "."],
	["func f():\n\tvar a = 1; var b = 2\n", "TF", "F."],
]

# [source, expected statement_line per line]
var continuation_cases = [
	["var a = 1 + \\\n\t2 + \\\n  3\nvar b\n", [1, 1, 1, 4]],
	# Brackets may span a backslash continuation.
	["var a = max(1, \\\n\t2)\n", [1, 1]],
	["func f():\n\tif true and \\\n\t\ttrue:\n\t\tpass\n", [1, 2, 2, 4]],
	# Godot skips blank and comment lines after a backslash.
	["var a = 1 + \\\n\t# c\n\n\t2\nvar b\n", [1, 1, 1, 1, 5]],
	# A backslash in a comment or a string does not continue the line.
	["var a = 1 # \\\nvar b = '\\\\'\nvar c\n", [1, 2, 3]],
	# Godot accepts a backslash before the end of the file.
	["var a = 1 \\\n", [1]],
]


func test_corpus_scopes(entry = use_parameters(SCOPES.keys())) -> void:
	var states = _track(_source(entry))
	assert_eq(_scope_letters(states), SCOPES[entry], entry)
	assert_eq(_opened_letters(states), OPENED[entry], entry)


func test_corpus_continuations(entry = use_parameters(SCOPES.keys())) -> void:
	var lines = []
	for state in _track(_source(entry)):
		if state.is_continuation():
			lines.append(state.original_line)
	assert_eq_deep(lines, CONTINUATIONS.get(entry, []))


func test_corpus_function_ranges_match_the_goldens(entry = use_parameters(SCOPES.keys())) -> void:
	var path = "%s/%s/expected.metadata.json" % [CORPUS_DIR, entry]
	var golden = JSON.parse_string(FileAccess.get_file_as_string(path))
	var expected = []
	for function in golden.functions:
		expected.append(
			[
				function.name,
				int(function.start_line),
				int(function.end_line),
				function.class_scope,
				function.is_static
			]
		)
	assert_eq_deep(_functions(_track(_source(entry))), expected)


func test_class_body_and_function_body_are_told_apart() -> void:
	var states = _track(_source("class_level"))
	# Line 4 is `var value: int = 7` in Inner, line 7 is the body of get_value.
	assert_false(states[3].scope.is_function_body())
	assert_eq(states[3].scope.class_scope(), "Inner")
	assert_true(states[6].scope.is_function_body())
	assert_eq(states[6].scope.class_scope(), "Inner")
	assert_eq(states[9].scope.class_scope(), "")
	# A lambda body counts as a function body, also outside any function.
	states = _track("var f = func():\n\tpass\n")
	assert_false(states[0].scope.is_function_body())
	assert_true(states[1].scope.is_function_body())


func test_split_lines(case = use_parameters(split_cases)) -> void:
	assert_eq_deep(Array(InstrumentationBlockTracker.split_lines(case[0])), case[1])


func test_structure(case = use_parameters(structure_cases)) -> void:
	var states = _track(case[0])
	assert_eq(_scope_letters(states), case[1], case[0])
	assert_eq(_opened_letters(states), case[2], case[0])


func test_continuation(case = use_parameters(continuation_cases)) -> void:
	var lines = []
	for state in _track(case[0]):
		lines.append(state.statement_line)
	assert_eq_deep(lines, case[1])


func test_nested_class_names() -> void:
	var source = "class A:\n\tclass B:\n\t\tstatic func f():\n\t\t\tpass\n\tfunc g():\n\t\tpass\n"
	var states = _track(source)
	assert_eq_deep(Array(states[3].scope.class_names), ["A", "B"])
	assert_eq_deep(_functions(states), [["f", 3, 4, "B", true], ["g", 5, 6, "A", false]])


func test_function_range_ends_at_the_last_line_with_code() -> void:
	var source = "func f():\n\tvar a = 1 + \\\n\t\t2\n\t# comment\n\nfunc g():\n\tpass\n\n"
	assert_eq_deep(_functions(_track(source)), [["f", 1, 3, "", false], ["g", 6, 7, "", false]])


func test_function_range_includes_a_continued_header_and_a_lambda_body() -> void:
	var source = "func f() \\\n\t\t-> Callable:\n\treturn func():\n\t\treturn 1\n"
	assert_eq_deep(_functions(_track(source)), [["f", 1, 4, "", false]])


func test_crlf_gives_the_same_state_as_lf(entry = use_parameters(SCOPES.keys())) -> void:
	var source = _source(entry)
	assert_false(source.contains("\r"))
	assert_eq_deep(
		_plain_states(_track(source.replace("\n", "\r\n"))), _plain_states(_track(source))
	)


func test_final_newline_does_not_add_a_line(entry = use_parameters(SCOPES.keys())) -> void:
	var source = _source(entry)
	assert_true(source.ends_with("\n"))
	assert_eq_deep(_plain_states(_track(source)), _plain_states(_track(source.trim_suffix("\n"))))


func test_output_is_deterministic(entry = use_parameters(SCOPES.keys())) -> void:
	var source = _source(entry)
	assert_eq_deep(_plain_states(_track(source)), _plain_states(_track(source)))


func _source(entry: String) -> String:
	return FileAccess.get_file_as_string("%s/%s/source.gd" % [CORPUS_DIR, entry])


func _track(source: String) -> Array[InstrumentationLineState]:
	var request = InstrumentationRequest.new()
	request.source = source
	var result = InstrumentationBlockTracker.track(request)
	assert_null(result.error, source)
	assert_eq(result.line_states.size(), result.source_lines.size(), source)
	return result.line_states


func _scope_letters(states: Array[InstrumentationLineState]) -> String:
	var letters = ""
	for state in states:
		letters += KIND_LETTERS[state.scope.kind]
	return letters


func _opened_letters(states: Array[InstrumentationLineState]) -> String:
	var letters = ""
	for state in states:
		letters += "." if state.opened_scope == null else KIND_LETTERS[state.opened_scope.kind]
	return letters


# [name, start_line, end_line, class_scope, is_static] of every named function.
func _functions(states: Array[InstrumentationLineState]) -> Array:
	var functions = []
	for state in states:
		var scope = state.opened_scope
		if scope == null:
			continue
		var is_static = scope.kind == InstrumentationBlockScope.Kind.STATIC_FUNC
		if is_static or scope.kind == InstrumentationBlockScope.Kind.FUNC:
			functions.append(
				[scope.name, scope.start_line, scope.end_line, scope.class_scope(), is_static]
			)
	return functions


# The states as plain arrays, which assert_eq_deep compares by value.
func _plain_states(states: Array[InstrumentationLineState]) -> Array:
	var plain = []
	for state in states:
		plain.append(
			[
				state.original_line,
				state.code,
				state.statement_line,
				_plain_scope(state.scope),
				_plain_scope(state.opened_scope)
			]
		)
	return plain


func _plain_scope(scope: InstrumentationBlockScope) -> Array:
	if scope == null:
		return []
	return [scope.kind, scope.name, Array(scope.class_names), scope.start_line, scope.end_line]
