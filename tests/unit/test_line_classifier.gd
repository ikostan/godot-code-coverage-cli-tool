extends GutTest

# Line classification (#10), Instrumentation Contract v1.7 §4 and the General
# classification rules of the Seed Corpus Specification.
#
# Classifications are compared as one letter per original line: E executable,
# N non_executable, S structural.

const CORPUS_DIR = "res://tests/corpus"
const SCRIPT_PATH = "res://classified.gd"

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

const LETTERS = {
	InstrumentationLineClassifier.EXECUTABLE: "E",
	InstrumentationLineClassifier.NON_EXECUTABLE: "N",
	InstrumentationLineClassifier.STRUCTURAL: "S",
}

const UNSUPPORTED = InstrumentationError.InstrumentationStatus.UNSUPPORTED_SYNTAX
const INVALID = InstrumentationError.InstrumentationStatus.INVALID_SOURCE

const MATCH = InstrumentationLineClassifier.REASON_MATCH
const ACCESSORS = InstrumentationLineClassifier.REASON_ACCESSORS
const UNRECOGNIZED = InstrumentationLineClassifier.REASON_UNRECOGNIZED

# [source, expected letters]. Contract §4.2, in the order of its table.
var contract_cases = [
	["func f(a):\n\tfor i in a:\n\t\tprint(i)\n", "SSE"],
	["func f(a):\n\tfor i: int in a:\n\t\tprint(i)\n", "SSE"],
	["func f(a):\n\twhile a:\n\t\ta -= 1\n", "SSE"],
	["func f(a):\n\tfor i in a:\n\t\tbreak\n", "SSE"],
	["func f(a):\n\tfor i in a:\n\t\tcontinue\n", "SSE"],
	["func f():\n\tpass\n", "SE"],
	["func f():\n\treturn\n", "SE"],
	["signal a\nsignal b(c: int)\n", "NN"],
	["const A = 1\nconst B: int = 2\nconst C := 3\n", "NNN"],
	["func f():\n\tconst A = 1\n", "SN"],
	["enum { A, B = 2 }\nenum E { C }\n", "NN"],
	["class_name Thing\nextends Node\n", "SS"],
	["class_name Thing extends Node\n", "S"],
	["@tool\n@icon('a.png')\nextends Node\n", "SSS"],
	["@export_range(0, 10)\nvar a = 1\n@onready\nvar b\n", "SESN"],
	["func f():\n\t@warning_ignore('unused_variable')\n\tvar a = 1\n", "SSE"],
	# Several simple statements on one line.
	["func f(a, b):\n\ta = 1; b = 2\n", "SE"],
	["func f(a):\n\tvar b; a = 1\n", "SE"],
	["func f():\n\tvar a; var b\n", "SN"],
	["var a; var b = 1\n", "E"],
	["var a; @export_group('A')\n", "N"],
	["func f():\n\tpass;\n", "SE"],
	# Blank and comment lines inside a backslash continuation.
	["var a = 1 + \\\n\t# c\n\n\t2\nvar b\n", "ENNSN"],
]

# [source, expected letters]
var rule_cases = [
	["", "N"],
	["\n  \n\t# c\n## d\n#region e\n", "NNNNN"],
	# A declaration is executable only with an initializer.
	["var a\nvar b: int\nvar c: Array[int]\nstatic var d: int\n", "NNNN"],
	["var a = 1\nvar b: int = 1\nvar c := 1\nstatic var d = 1\n", "EEEE"],
	["@export var a: int\n@onready var b\n@export_range(0, 9) var c: int\n", "NNN"],
	["@export var a: int = 1\n@onready var b = $B\n@export_range(0, 9) var c := 1\n", "EEE"],
	["func f():\n\tvar a\n\tvar b: int\n\tvar c = 1\n\tvar d := 1\n", "SNNEE"],
	["class A:\n\tvar a\n\tvar b = 1\n\tstatic var c = 1\n", "SNEE"],
	# `=`, `:`, `;` and keywords inside strings, comments and brackets are not code.
	["var a # = 1\nvar b: int # get: set\n", "NN"],
	["var a = 'x: get = y; match z'\nvar b = {1: 2, 'c': {3: 4}}\n", "EE"],
	["var a: Dictionary[String, int] = {}\n", "E"],
	# Headers.
	["@rpc('any_peer') func f():\n\tpass\n", "SE"],
	["@abstract class A extends Node:\n\tstatic func f():\n\t\tpass\n", "SSE"],
	["class A:\n\textends Node\n\tvar a = 1\n", "SSE"],
	[
		"func f(a):\n\tif a:\n\t\treturn\n\telif not a:\n\t\treturn\n\telse:\n\t\treturn\n",
		"SSESESE"
	],
	# A lambda's header is structural whatever the statement around it does.
	["var f = func():\n\treturn 1\n", "SE"],
	["var f: Callable = func(a: int = 1) -> int:\n\treturn a\n", "SE"],
	["func f(a):\n\ta = func():\n\t\tvar b\n\t\tb = 1\n\treturn a\n", "SSNEE"],
	["func f():\n\treturn func named():\n\t\treturn func():\n\t\t\tpass\n", "SSSE"],
	# Only the first line of a continued statement has its classification.
	["func f(a, \\\n\t\tb):\n\tif a and \\\n\t\t\tb:\n\t\treturn a + \\\n\t\t\tb\n", "SSSSES"],
	["var a \\\n\t: int \\\n\t= 1\n", "ESS"],
	["enum E \\\n\t{ A }\nsignal a \\\n\t(b)\n", "NSNS"],
	["var f = \\\n\tfunc():\n\t\treturn 1\n", "SSE"],
	["\\\nvar a = 1\n", "ES"],
	# A lambda as the initializer of a declaration, outside a function.
	["class A:\n\t@export var f = func():\n\t\treturn 1\n", "SSE"],
	["const F = func():\n\tpass\n", "SE"],
	# Statements that start with a call, a literal, a node or an operator word.
	[
		"func f(a):\n\tawait a\n\tassert(a)\n\tbreakpoint\n\t'note'\n\t$A.b()\n\t%A.b = 1\n\t(a).b()\n",
		"SEEEEEEE"
	],
	# Names that are keywords elsewhere, or only start like one.
	["func f():\n\tget('a')\n\tset('a', 1)\n\tvariable = 1\n\tformat.a()\n", "SEEEE"],
	["func f(a):\n\ta.match('b')\n\tvar match = 1\n\tvar get: int = 1\n", "SEEE"],
	# A variable whose type only starts like an accessor.
	["var a: getter\nvar b: settings = 1\n", "NE"],
]

# Godot allows these directly in a class body, where nothing runs them.
var class_body_filler_cases = [
	["class A:\n\tpass\n", "SN"],
	["class A extends Node:\n\tpass # c\nvar a = 1\n", "SNE"],
	["pass\n", "N"],
	['\'note\'\n"note"\n"""note"""\n', "NNN"],
	['r\'note\'\nr"note"\nclass A:\n\tr"""note"""\n', "NNSN"],
	["pass; var a = 1\n", "E"],
	[";\n", "N"],
	["@warning_ignore('a') 'note'\n''\n\"\"\n", "NNN"],
	["'note'; pass # c\n", "N"],
]

# [source, expected line, expected reason]
var refused_cases = [
	["func f(a):\n\tmatch a:\n\t\t1:\n\t\t\tpass\n", 2, MATCH],
	["func f(a):\n\tmatch(a):\n\t\t1: return 1\n\t\t_: return 2\n", 2, MATCH],
	["func f(a):\n\tpass\n\tif a:\n\t\tmatch a:\n\t\t\t1:\n\t\t\t\tpass\n", 4, MATCH],
	["var f = func(a):\n\tmatch a:\n\t\tvar b when b > 1:\n\t\t\tpass\n", 2, MATCH],
	["func f(a):\n\tmatch \\\n\t\t\ta:\n\t\t1:\n\t\t\tpass\n", 2, MATCH],
	# Accessors in an indented block.
	["var a:\n\tget:\n\t\treturn 1\n", 1, ACCESSORS],
	["var a: int:\n\tget:\n\t\treturn 1\n\tset(v):\n\t\ta = v\n", 1, ACCESSORS],
	["var a: int = 1:\n\tset(v): a = v\n", 1, ACCESSORS],
	["var a := 1:\n\tset(v):\n\t\ta = v\n", 1, ACCESSORS],
	["var a = {1: 2}:\n\tget = g\n", 1, ACCESSORS],
	["class A:\n\tvar b\n\t@export var a: int:\n\t\tget = g\n", 3, ACCESSORS],
	["static var a: int:\n\tget = g\n", 1, ACCESSORS],
	# Accessors on the line of the declaration.
	["var a: get = g\n", 1, ACCESSORS],
	["var a: set = s, get = g\n", 1, ACCESSORS],
	["var a: int: get = g\n", 1, ACCESSORS],
	["var a: Array[int]: set = s\n", 1, ACCESSORS],
	["var a = 1: set = s\n", 1, ACCESSORS],
	["var a := 1: set = s\n", 1, ACCESSORS],
	# The line of the declaration, also in a continued statement or after another.
	["var a: int \\\n\t: get = g\n", 1, ACCESSORS],
	["var a = 1; var b: get = g\n", 1, ACCESSORS],
	["var a = 1; \\\n\tvar b: get = g\n", 2, ACCESSORS],
	# The lowest line wins.
	["var a: get = g\nfunc f(b):\n\tmatch b:\n\t\t1:\n\t\t\tpass\n", 1, ACCESSORS],
	["func f(b):\n\tmatch b:\n\t\t1:\n\t\t\tpass\nvar a: get = g\n", 2, MATCH],
	# Statements that Godot does not allow there either.
	["var a\nprint(a)\n", 2, UNRECOGNIZED],
	["var r\nr = 'a'\n", 2, UNRECOGNIZED],
	["class A:\n\ta = 1\n", 2, UNRECOGNIZED],
	["if true:\n\tpass\n", 1, UNRECOGNIZED],
	["class A:\n\tvar a\n\tfor i in 3:\n\t\tpass\n", 3, UNRECOGNIZED],
	["while true:\n\tpass\n", 1, UNRECOGNIZED],
	["func f():\n\ta:\n\t\tpass\n", 2, UNRECOGNIZED],
	# A lambda does not make the statement around it a declaration.
	["a = func():\n\tpass\n", 1, UNRECOGNIZED],
	["class A:\n\ta = func():\n\t\tpass\n", 2, UNRECOGNIZED],
	["print(1) if true else func():\n\tpass\n", 1, UNRECOGNIZED],
	# A string that is part of an expression is not a comment.
	['"x".to_upper()\n', 1, UNRECOGNIZED],
	['r"x".to_upper()\n', 1, UNRECOGNIZED],
	["class A:\n\t'x' + 'y'\n", 2, UNRECOGNIZED],
	['"""x""".length()\n', 1, UNRECOGNIZED],
	["'x' \\\n\t.length()\n", 1, UNRECOGNIZED],
	["pass; 'x'.length()\n", 1, UNRECOGNIZED],
]

# [source, expected status, expected line]. Contract §4.1 and §4.2 outcomes of the
# block tracker, which must come through unchanged.
var tracker_cases = [
	["var a = [\n]\n", UNSUPPORTED, 1],
	["func f(): return 1\n", UNSUPPORTED, 1],
	["func f(a):\n\tif a: return\n", UNSUPPORTED, 2],
	["func f(a):\n\ta.map(func(b): return b * 2)\n", UNSUPPORTED, 2],
	["func f(a):\n\ta = 1; if a:\n\t\tpass\n", UNSUPPORTED, 2],
	["var a = '''b\n'''\n", UNSUPPORTED, 1],
	["@abstract func f()\n", UNSUPPORTED, 1],
	["func f():\n\tpass\nfunc g():\n    pass\n", INVALID, 4],
	["func f():\nvar a\n", INVALID, 1],
	["var a = 1)\n", INVALID, 1],
	# The tracker's error wins over a classification error on an earlier line (§8).
	["var a: get = g\nvar b = [\n]\n", UNSUPPORTED, 2],
]


func test_corpus_matches_golden(entry = use_parameters(SUCCESS_ENTRIES)) -> void:
	var golden: Dictionary = JSON.parse_string(_read(entry, "expected.metadata.json"))
	var expected = []
	for mapping in golden["line_mappings"]:
		expected.append(mapping["classification"])
	var result = _classify(_read(entry, "source.gd"))
	assert_null(result.error, entry)
	assert_eq_deep(Array(result.classifications), expected)
	assert_eq_deep(Array(result.executable_lines), _ints(golden["executable_lines"]))
	assert_eq_deep(Array(result.skipped_lines), _ints(golden["skipped_lines"]))


func test_contract_table(case = use_parameters(contract_cases)) -> void:
	_assert_letters(case)


func test_classification_rules(case = use_parameters(rule_cases)) -> void:
	_assert_letters(case)


func test_class_body_fillers(case = use_parameters(class_body_filler_cases)) -> void:
	_assert_letters(case)


func test_refusal(case = use_parameters(refused_cases)) -> void:
	var result = _classify(case[0])
	assert_not_null(result.error, case[0])
	if result.error == null:
		return
	assert_eq(result.error.status, UNSUPPORTED, case[0])
	assert_eq(result.error.original_line, case[1], case[0])
	assert_eq(result.error.reason, case[2], case[0])
	assert_eq(result.error.script_path, SCRIPT_PATH, case[0])
	_assert_no_lines(result, case[0])


func test_tracker_error_is_returned_unchanged(case = use_parameters(tracker_cases)) -> void:
	var tracked = _track(case[0])
	var result = InstrumentationLineClassifier.classify(tracked, SCRIPT_PATH)
	assert_not_null(result.error, case[0])
	if result.error == null:
		return
	assert_same(result.error, tracked.error, case[0])
	assert_eq(result.error.status, case[1], case[0])
	assert_eq(result.error.original_line, case[2], case[0])
	_assert_no_lines(result, case[0])


func test_crlf_gives_the_same_result_as_lf(entry = use_parameters(SUCCESS_ENTRIES)) -> void:
	var source = _read(entry, "source.gd")
	assert_eq(_letters(source.replace("\n", "\r\n")), _letters(source), entry)


func test_output_is_deterministic(entry = use_parameters(SUCCESS_ENTRIES)) -> void:
	var source = _read(entry, "source.gd")
	assert_eq(_letters(source), _letters(source), entry)


func _read(entry: String, file_name: String) -> String:
	var path = "%s/%s/%s" % [CORPUS_DIR, entry, file_name]
	var text = FileAccess.get_file_as_string(path)
	assert_false(text.is_empty(), "cannot read " + path)
	return text


func _track(source: String) -> InstrumentationBlockTrackerResult:
	var request = InstrumentationRequest.new()
	request.source = source
	request.script_path = SCRIPT_PATH
	return InstrumentationBlockTracker.track(request)


func _classify(source: String) -> InstrumentationLineClassifierResult:
	return InstrumentationLineClassifier.classify(_track(source), SCRIPT_PATH)


func _assert_letters(case: Array) -> void:
	assert_eq(_letters(case[0]), case[1], JSON.stringify(case[0]))


# Also checks that the two line lists are ascending and split all lines between
# them as the classifications say.
func _letters(source: String) -> String:
	var result = _classify(source)
	assert_null(result.error, "refused " + JSON.stringify(source))
	var letters = ""
	var executable = []
	var skipped = []
	for index in result.classifications.size():
		var letter = LETTERS.get(result.classifications[index], "?")
		letters += letter
		if letter == "E":
			executable.append(index + 1)
		else:
			skipped.append(index + 1)
	assert_eq(letters.length(), InstrumentationBlockTracker.split_lines(source).size())
	assert_eq_deep(Array(result.executable_lines), executable)
	assert_eq_deep(Array(result.skipped_lines), skipped)
	return letters


func _assert_no_lines(result: InstrumentationLineClassifierResult, label: String) -> void:
	assert_true(result.classifications.is_empty(), label)
	assert_true(result.executable_lines.is_empty() and result.skipped_lines.is_empty(), label)


# Godot parses every JSON number as a float.
func _ints(values: Array) -> Array:
	return values.map(func(value): return int(value))
