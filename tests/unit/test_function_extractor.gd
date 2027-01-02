extends GutTest

# FunctionMetadata extraction (#12), Instrumentation Contract v1.7 §3.4 and §7
# and the FunctionMetadata rules of the Seed Corpus Specification.
#
# Functions are compared as rows: [name, start_line, end_line, class_scope,
# is_static].

const CORPUS_DIR = "res://tests/corpus"

const SUCCESS_ENTRIES = [
	"basic_statements",
	"control_flow",
	"multiline",
	"lambdas",
	"static_init",
	"typed_annotations",
	"class_level",
	"autoload_style",
	"await_coroutines",
	"disabled_instrumentation",
]

# [source, expected rows]
var end_line_cases = [
	# Trailing blank lines and comments, indented or not, are not part of it.
	["func f():\n\tpass\n\t# a\n\n# b\n", [["f", 1, 2, "", false]]],
	[
		"func f():\n\tpass\n\n\t# a\nfunc g():\n\tpass\n",
		[["f", 1, 2, "", false], ["g", 5, 6, "", false]],
	],
	# A trailing comment on the last statement does not change its line.
	["func f():\n\tpass # a\n", [["f", 1, 2, "", false]]],
	# The last statement is backslash-continued, also with a dedented line.
	["func f():\n\tvar a = 1 + \\\n\t\t2\n", [["f", 1, 3, "", false]]],
	["func f():\n\tvar a = 1 + \\\n2\n\nvar b\n", [["f", 1, 3, "", false]]],
	# Blank and comment lines inside that statement.
	["func f():\n\tvar a = 1 + \\\n\t# c\n\n\t\t2\n# d\n", [["f", 1, 5, "", false]]],
	# The function ends inside nested blocks.
	["func f():\n\tif true:\n\t\twhile false:\n\t\t\tpass\nvar a\n", [["f", 1, 4, "", false]]],
	# The function ends with a lambda body, and with a lambda inside a lambda.
	["func f():\n\tvar g = func():\n\t\treturn 1\n", [["f", 1, 3, "", false]]],
	[
		"func f():\n\tvar g = func():\n\t\treturn func():\n\t\t\treturn 1\n\n",
		[["f", 1, 4, "", false]],
	],
]

# [source, expected rows]
var header_cases = [
	# The header is the first line of a continued declaration.
	["func f(a, \\\n\t\tb):\n\tpass\n", [["f", 1, 3, "", false]]],
	["static \\\nfunc f():\n\tpass\n", [["f", 1, 3, "", true]]],
	# An annotation on its own line is not the header line.
	['@rpc("any_peer")\nfunc f():\n\tpass\n', [["f", 2, 3, "", false]]],
	['@rpc("any_peer") static func f():\n\tpass\n', [["f", 1, 2, "", true]]],
	# Typed parameters and return type.
	["func f(a: int = 1) -> Array[int]:\n\treturn [a]\n", [["f", 1, 2, "", false]]],
]

# [source, expected rows]
var class_scope_cases = [
	# Only the nearest class name, and the outer one again after the inner ends.
	[
		"class A:\n\tclass B:\n\t\tfunc f():\n\t\t\tpass\n\tfunc g():\n\t\tpass\nfunc h():\n\tpass\n",
		[["f", 3, 4, "B", false], ["g", 5, 6, "A", false], ["h", 7, 8, "", false]],
	],
	[
		"class A extends Node:\n\tstatic func f():\n\t\tpass\n\tfunc g():\n\t\tpass\n",
		[["f", 2, 3, "A", true], ["g", 4, 5, "A", false]],
	],
	# class_name names the file's class, which is still top level.
	["class_name Thing\nfunc f():\n\tpass\n", [["f", 2, 3, "", false]]],
]

# Sources with no function.
var no_function_sources = [
	"",
	"extends Node\nvar a = 1\n",
	"class A:\n\tvar a\n",
	# Lambdas are not functions, with or without a name.
	"var f = func():\n\treturn 1\n",
	"var f = func named():\n\treturn 1\n",
	"class A:\n\tstatic var f = func():\n\t\treturn 1\n",
	# Property accessors are not functions. The classifier refuses them.
	"var a: int:\n\tget:\n\t\treturn 1\n\tset(v):\n\t\ta = v\n",
]


func test_corpus_functions_match_golden(entry = use_parameters(SUCCESS_ENTRIES)) -> void:
	var golden: Dictionary = JSON.parse_string(_read(entry, "expected.metadata.json"))
	var expected: Array = []
	for function in golden["functions"]:
		var start = int(function["start_line"])
		var end = int(function["end_line"])
		var row = [function["name"], start, end, function["class_scope"], function["is_static"]]
		expected.append(row)
	assert_eq(_rows(_read(entry, "source.gd"), _corpus_config(entry)), expected, entry)


func test_end_line(params = use_parameters(end_line_cases)) -> void:
	assert_eq(_rows(params[0]), params[1], JSON.stringify(params[0]))


func test_header_line(params = use_parameters(header_cases)) -> void:
	assert_eq(_rows(params[0]), params[1], JSON.stringify(params[0]))


func test_class_scope(params = use_parameters(class_scope_cases)) -> void:
	assert_eq(_rows(params[0]), params[1], JSON.stringify(params[0]))


func test_source_without_functions(source = use_parameters(no_function_sources)) -> void:
	assert_eq(_rows(source), [], JSON.stringify(source))


func test_lambda_in_a_function_is_not_listed() -> void:
	var source = "func f():\n\tvar g = func named():\n\t\treturn 1\n\treturn g\n"
	assert_eq(_rows(source), [["f", 1, 4, "", false]])


func test_output_is_deterministic() -> void:
	var source = _read("class_level", "source.gd")
	assert_eq(_rows(source), _rows(source))


func test_disabled_metadata_returns_no_functions() -> void:
	var config = InstrumentationConfig.new()
	config.emit_function_metadata = false
	assert_eq(_rows(_read("class_level", "source.gd"), config), [])


func _read(entry: String, file_name: String) -> String:
	var path = "%s/%s/%s" % [CORPUS_DIR, entry, file_name]
	var text = FileAccess.get_file_as_string(path)
	assert_false(text.is_empty(), "cannot read " + path)
	return text


# The default configuration with the entry's config.json applied, if it has one.
func _corpus_config(entry: String) -> InstrumentationConfig:
	var config = InstrumentationConfig.new()
	var path = "%s/%s/config.json" % [CORPUS_DIR, entry]
	if FileAccess.file_exists(path):
		var overrides: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for key in overrides:
			config.set(key, overrides[key])
	return config


func _rows(source: String, config: InstrumentationConfig = InstrumentationConfig.new()) -> Array:
	var request = InstrumentationRequest.new()
	request.source = source
	request.script_path = "res://tracked.gd"
	var tracked = InstrumentationBlockTracker.track(request)
	assert_null(tracked.error, "tracker refused " + JSON.stringify(source))
	var rows: Array = []
	for function in InstrumentationFunctionExtractor.extract(tracked, config):
		var start = function.start_line
		var end = function.end_line
		var row = [function.name, start, end, function.class_scope, function.is_static]
		rows.append(row)
	return rows
