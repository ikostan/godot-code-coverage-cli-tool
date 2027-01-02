extends GutTest

# Refusals of the block tracker (#11), Instrumentation Contract v1.7 §4.1, §4.2
# and §8.

const SCRIPT_PATH = "res://tests/corpus/example/source.gd"
const UNSUPPORTED_DIR = "res://tests/corpus/edge_cases_unsupported_syntax"

const UNSUPPORTED = InstrumentationError.InstrumentationStatus.UNSUPPORTED_SYNTAX
const INVALID = InstrumentationError.InstrumentationStatus.INVALID_SOURCE

const BRACKET = InstrumentationBlockTracker.REASON_BRACKET_CONTINUATION
const MULTI_LINE_STRING = InstrumentationBlockTracker.REASON_MULTI_LINE_STRING
const COMPOUND = InstrumentationBlockTracker.REASON_ONE_LINE_COMPOUND
const ONE_LINE_LAMBDA = InstrumentationBlockTracker.REASON_ONE_LINE_LAMBDA
const INCOMPLETE_FUNCTION = InstrumentationBlockTracker.REASON_INCOMPLETE_FUNCTION
const MIXED = InstrumentationBlockTracker.REASON_MIXED_INDENTATION
const BAD_DEDENT = InstrumentationBlockTracker.REASON_BAD_DEDENT
const UNEXPECTED_INDENT = InstrumentationBlockTracker.REASON_UNEXPECTED_INDENT
const MISSING_BODY = InstrumentationBlockTracker.REASON_MISSING_BODY
const UNTERMINATED = InstrumentationBlockTracker.REASON_UNTERMINATED_STRING
const UNMATCHED = InstrumentationBlockTracker.REASON_UNMATCHED_BRACKET

# [source, expected status, expected line, expected reason]
var cases = [
	# Bracket still open at the end of a logical line.
	["var a = [\n\t1,\n]\n", UNSUPPORTED, 1, BRACKET],
	["var a\nvar b = {\n}\n", UNSUPPORTED, 2, BRACKET],
	["func f(\n\ta\n):\n\tpass\n", UNSUPPORTED, 1, BRACKET],
	# The line of the outermost open bracket, not the line where it was noticed.
	["var a = (1) + \\\n\tmax(1, \\\n\t[2,\n\t3])\n", UNSUPPORTED, 2, BRACKET],
	# A string over several lines. Godot allows it for every quote style.
	['var a\nvar b = """x\ny"""\n', UNSUPPORTED, 2, MULTI_LINE_STRING],
	["var a = '''x\n'''\n", UNSUPPORTED, 1, MULTI_LINE_STRING],
	['var a = "x\ny"\n', UNSUPPORTED, 1, MULTI_LINE_STRING],
	['var a = "x\\\ny"\n', UNSUPPORTED, 1, MULTI_LINE_STRING],
	# In Godot the next quote ends the string, also inside what looks like a
	# comment or another string.
	['var a = "x\nvar b # "\n', UNSUPPORTED, 1, MULTI_LINE_STRING],
	["var a = \"x\nvar b = \" + 'y'\n", UNSUPPORTED, 1, MULTI_LINE_STRING],
	# Compound statement on one line.
	["func f(): return 1\n", UNSUPPORTED, 1, COMPOUND],
	["static func f() -> int: return 1\n", UNSUPPORTED, 1, COMPOUND],
	["class A: var a = 1\n", UNSUPPORTED, 1, COMPOUND],
	["func f(x):\n\tif x: return\n", UNSUPPORTED, 2, COMPOUND],
	["func f(x):\n\tif x:\n\t\tpass\n\telif 1: pass\n", UNSUPPORTED, 4, COMPOUND],
	["func f(x):\n\tif x:\n\t\tpass\n\telse: pass\n", UNSUPPORTED, 4, COMPOUND],
	["func f(x):\n\twhile x: x -= 1\n", UNSUPPORTED, 2, COMPOUND],
	["func f(x):\n\tfor i: int in x: print(i)\n", UNSUPPORTED, 2, COMPOUND],
	# The header's colon and the body are on one logical line.
	["func f(x):\n\tif x and \\\n\t\t\tx: \\\n\t\t\treturn\n", UNSUPPORTED, 3, COMPOUND],
	# A header after a semicolon.
	["func f(x):\n\tx = 1; if x: return\n", UNSUPPORTED, 2, COMPOUND],
	["func f(x):\n\tx = 1; if x:\n\t\treturn\n", UNSUPPORTED, 2, COMPOUND],
	["func f(x):\n\tx = 1; var g = func():\n\t\treturn\n", UNSUPPORTED, 2, COMPOUND],
	# Lambda with its body on the header's line.
	["func f(arr):\n\tarr.map(func(x): return x * 2)\n", UNSUPPORTED, 2, ONE_LINE_LAMBDA],
	["var f = func(): return 1\n", UNSUPPORTED, 1, ONE_LINE_LAMBDA],
	["func f(arr):\n\tif arr.any(func(x): return x):\n\t\tpass\n", UNSUPPORTED, 2, ONE_LINE_LAMBDA],
	["func f(g = func(): return 1):\n\tpass\n", UNSUPPORTED, 1, ONE_LINE_LAMBDA],
	# After an operator that also starts or separates a node path.
	['var a = "%s" % func(): return 1\n', UNSUPPORTED, 1, ONE_LINE_LAMBDA],
	['var a = "%s" %func g(b): return b\n', UNSUPPORTED, 1, ONE_LINE_LAMBDA],
	["var a = 1 / func(): return 1\n", UNSUPPORTED, 1, ONE_LINE_LAMBDA],
	# A function without a body.
	["@abstract class A:\n\t@abstract func f() -> int\n", UNSUPPORTED, 2, INCOMPLETE_FUNCTION],
	["var a; @abstract func f()\n", UNSUPPORTED, 1, INCOMPLETE_FUNCTION],
	["func ():\n\tpass\n", UNSUPPORTED, 1, INCOMPLETE_FUNCTION],
	# Mixed indentation, in one line and across the file.
	["func f():\n\tif 1:\n\t    pass\n", INVALID, 3, MIXED],
	["func f():\n\tpass\nfunc g():\n    pass\n", INVALID, 4, MIXED],
	# Two tabs are not less than four spaces, so the header is not blamed.
	["func f():\n    if 1:\n\t\tpass\n", INVALID, 3, MIXED],
	# Indentation that does not fit the open blocks.
	["func f():\n\t\tpass\n\tpass\n", INVALID, 3, BAD_DEDENT],
	["func f():\n\tpass\n\t\tpass\n", INVALID, 3, UNEXPECTED_INDENT],
	["\tvar a\n", INVALID, 1, UNEXPECTED_INDENT],
	["func f():\n# c\nvar a\n", INVALID, 1, MISSING_BODY],
	["func f():\n\tif 1:\n\n", INVALID, 2, MISSING_BODY],
	# A string that is never closed.
	['var a\nvar b = "x\nvar c\n', INVALID, 2, UNTERMINATED],
	["var a = 'x\\'\n", INVALID, 1, UNTERMINATED],
	['var a = """x"\n', INVALID, 1, UNTERMINATED],
	# A closing bracket with no opener, or with the wrong one.
	["var a\nvar b = 1)\n", INVALID, 2, UNMATCHED],
	["var a = (1]\n", INVALID, 1, UNMATCHED],
	["var a = 1 + \\\n\t2}\n", INVALID, 2, UNMATCHED],
]

# Two errors each. The one on the lowest line must be returned.
var precedence_cases = [
	["var a = [\n]\nvar b = 1)\n", UNSUPPORTED, 1, BRACKET],
	["var a = 1)\nvar b = [\n]\n", INVALID, 1, UNMATCHED],
	["func f():\nvar a = [\n]\n", INVALID, 1, MISSING_BODY],
	# Both in one logical statement, where the later line is read first.
	['func f(x):\n\tif x: x = \\\n\t\t"a\n', UNSUPPORTED, 2, COMPOUND],
	["func f(x):\n\tif x: x = \\\n\t\t1)\n", UNSUPPORTED, 2, COMPOUND],
	["func f(x):\n\tif x: x = \\\n\t\t[\n\t\t]\n", UNSUPPORTED, 2, COMPOUND],
	["func () \\\n\t\t: pass\n", UNSUPPORTED, 1, INCOMPLETE_FUNCTION],
	["var f = func(g = func(): return 1) \\\n\t\t: return g\n", UNSUPPORTED, 1, ONE_LINE_LAMBDA],
	# The colon after the semicolon belongs to the variable, not to the function.
	["@abstract func f() -> int; \\\n\tvar a: int\n", UNSUPPORTED, 1, INCOMPLETE_FUNCTION],
	# An unfinished statement is not blamed for what the string error hides.
	['func f() \\\n\t"a\n', INVALID, 2, UNTERMINATED],
	['var a = max(1, \\\n\t"a\n', INVALID, 2, UNTERMINATED],
]


func test_refusal(case = use_parameters(cases)) -> void:
	_assert_refused(case)


func test_lowest_line_wins(case = use_parameters(precedence_cases)) -> void:
	_assert_refused(case)


func test_refusals_do_not_depend_on_the_configuration() -> void:
	for case in cases:
		_assert_refused(case, false)


func test_unsupported_syntax_entry_matches_its_golden() -> void:
	var golden = JSON.parse_string(
		FileAccess.get_file_as_string(UNSUPPORTED_DIR + "/expected.error.json")
	)
	var source = FileAccess.get_file_as_string(UNSUPPORTED_DIR + "/source.gd")
	var status = InstrumentationError.InstrumentationStatus[golden.status]
	for enabled in [true, false]:
		_assert_refused([source, status, int(golden.original_line), golden.reason], enabled)


func _assert_refused(case: Array, enable_instrumentation: bool = true) -> void:
	var request = InstrumentationRequest.new()
	request.source = case[0]
	request.script_path = SCRIPT_PATH
	request.config.enable_instrumentation = enable_instrumentation
	var result = InstrumentationBlockTracker.track(request)
	assert_not_null(result.error, case[0])
	if result.error == null:
		return
	assert_eq(result.error.reason, case[3], case[0])
	assert_eq(result.error.original_line, case[2], case[0])
	assert_eq(result.error.status, case[1], case[0])
	assert_eq(result.error.script_path, SCRIPT_PATH)
	assert_true(result.source_lines.is_empty() and result.line_states.is_empty(), case[0])
