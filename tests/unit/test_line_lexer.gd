extends GutTest

# String and comment stripping for the block tracker (#11), Instrumentation
# Contract v1.5 §4.1.

# Every string form of GDScript, each holding every character that the tracker
# must not mistake for code.
var string_literals = [
	'"([{:#}])"',
	"'([{:#}])'",
	'"\\"([{:#"',
	"'\\'([{:#'",
	'"([{:#\\\\"',
	'"\'([{:#"',
	"'\"([{:#'",
	'r"([{:#\\d"',
	"r'([{:#\\d'",
	# Godot does not end a raw string at a backslash and its quote.
	'r"\\"([{:#"',
	'&"([{:#"',
	'^"([{:#"',
	'$"([{:#"',
	'%"([{:#"',
	'"""([{:#"""',
	'"""a "quoted" ([{:#"""',
	"'''([{:#'''",
	'""',
]

# [line, expected code]
var comment_cases = [
	["var a # ([{:", "var a "],
	['var a = "#" # "', 'var a = " " '],
	["# var a = (", ""],
	["\t# a", "\t"],
]


func test_string_contents_are_blanked(literal = use_parameters(string_literals)) -> void:
	var line = "f(%s) + 1" % literal
	var lexer = InstrumentationLineLexer.new(line)
	assert_eq(lexer.open_string, "", line)
	assert_eq(lexer.code.length(), line.length(), line)
	assert_true(lexer.code.begins_with("f(") and lexer.code.ends_with(") + 1"), line)
	var content = lexer.code.substr(2, literal.length())
	for character in "([{:#}])\\":
		assert_false(content.contains(character), line)


func test_string_contents_do_not_change_the_structure(
	literal = use_parameters(string_literals)
) -> void:
	var request = InstrumentationRequest.new()
	request.source = "func f():\n\tprint(%s)\n\tpass\n" % literal
	var result = InstrumentationBlockTracker.track(request)
	assert_null(result.error, literal)
	if result.error != null:
		return
	assert_null(result.line_states[1].opened_scope, literal)
	assert_false(result.line_states[2].is_continuation(), literal)


func test_comment_is_removed(case = use_parameters(comment_cases)) -> void:
	var lexer = InstrumentationLineLexer.new(case[0])
	assert_eq(lexer.code, case[1])
	assert_false(lexer.is_continued)


func test_comment_contents_do_not_change_the_structure() -> void:
	var request = InstrumentationRequest.new()
	request.source = "func f(): # ([{:\"' \\\n\tpass # if x: \\\n\t# ([{\\\n\tpass\n"
	var result = InstrumentationBlockTracker.track(request)
	assert_null(result.error)
	for state in result.line_states:
		assert_false(state.is_continuation(), "line %d" % state.original_line)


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
