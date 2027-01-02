extends GutTest

# String and comment stripping for the block tracker (#11), Instrumentation
# Contract v1.7 §4.1.

# Every string form of GDScript, holding the characters that the tracker must not
# mistake for code: [literal, what is left of it without the blanks].
var string_literals = [
	['"([{:#}])"', '""'],
	["'([{:#}])'", "''"],
	['"\\"([{:#"', '""'],
	["'\\'([{:#'", "''"],
	['"([{:#\\\\"', '""'],
	['"\'([{:#"', '""'],
	["'\"([{:#'", "''"],
	['r"([{:#\\d"', 'r""'],
	["r'([{:#\\d'", "r''"],
	# Godot does not end a raw string at a backslash and its quote.
	['r"\\"([{:#"', 'r""'],
	['&"([{:#"', '&""'],
	['^"([{:#"', '^""'],
	['$"([{:#"', '$""'],
	['%"([{:#"', '%""'],
	['"""([{:#"""', '""""""'],
	['"""a "quoted" ([{:#"""', '""""""'],
	["'''([{:#'''", "''''''"],
	['""', '""'],
]

# [line, expected code]
var comment_cases = [
	["var a # ([{:", "var a "],
	['var a = "#" # "', 'var a = " " '],
	["# var a = (", ""],
	["\t# a", "\t"],
]


func test_string_contents_are_blanked(case = use_parameters(string_literals)) -> void:
	var line = "f(%s)+1" % case[0]
	var lexer = InstrumentationLineLexer.new(line)
	assert_eq(lexer.open_string, "", line)
	assert_eq(lexer.code.length(), line.length(), line)
	assert_eq(lexer.code.replace(" ", ""), "f(%s)+1" % case[1], line)


func test_string_contents_do_not_change_the_structure(
	case = use_parameters(string_literals)
) -> void:
	_assert_one_function("func f():\n\tprint(%s)\n\tpass\n" % case[0])


func test_comment_is_removed(case = use_parameters(comment_cases)) -> void:
	var lexer = InstrumentationLineLexer.new(case[0])
	assert_eq(lexer.code, case[1])
	assert_false(lexer.is_continued)


func test_comment_contents_do_not_change_the_structure() -> void:
	_assert_one_function("func f(): # ([{:\"' \\\n\tpass # if x: \\\n\t# ([{\\\n\tpass\n")


func test_continuation_backslash() -> void:
	assert_true(InstrumentationLineLexer.new("var a = \\").is_continued)
	assert_true(InstrumentationLineLexer.new('var a = "x" \\').is_continued)
	assert_false(InstrumentationLineLexer.new("var a = \\ ").is_continued)
	assert_false(InstrumentationLineLexer.new("var a = \\ # c").is_continued)


func test_open_string_reports_its_delimiter() -> void:
	assert_eq(InstrumentationLineLexer.new('a = "b').open_string, '"')
	assert_eq(InstrumentationLineLexer.new("a = 'b\\'").open_string, "'")
	assert_eq(InstrumentationLineLexer.new('a = """b"').open_string, '"""')


func test_has_code() -> void:
	assert_true(InstrumentationLineLexer.new("\tpass").has_code())
	assert_true(InstrumentationLineLexer.new('"a').has_code())
	assert_false(InstrumentationLineLexer.new("").has_code())
	assert_false(InstrumentationLineLexer.new(" \t").has_code())
	assert_false(InstrumentationLineLexer.new("\t# a").has_code())


# The first line must open a function that holds every other line.
func _assert_one_function(source: String) -> void:
	var request = InstrumentationRequest.new()
	request.source = source
	var result = InstrumentationBlockTracker.track(request)
	assert_null(result.error, source)
	if result.error != null:
		return
	var function = result.line_states[0].opened_scope
	assert_not_null(function, source)
	if function == null:
		return
	assert_eq(function.kind, InstrumentationBlockScope.Kind.FUNC, source)
	assert_eq(function.end_line, result.line_states.size(), source)
	for state in result.line_states.slice(1):
		assert_same(state.scope, function, source)
		assert_null(state.opened_scope, source)
		assert_false(state.is_continuation(), source)
