extends GutTest

# Input types and configuration validation (#9), Instrumentation Contract §2,
# §3, §3.3 and §8.

const SCRIPT_PATH = "res://tests/corpus/example/source.gd"
const INVALID_CONFIG_DIR = "res://tests/corpus/edge_cases_invalid_config"

const REASON_EMPTY = "hit_recorder_expression is empty"
const REASON_NO_LINE = "hit_recorder_expression must contain {line}"
const REASON_UNKNOWN = "unknown placeholder %s in hit_recorder_expression"

var valid_templates = [
	"{line}",
	"__coverage_hit({line})",
	'CoverageCollector.record("{path}", {line})',
]

# [template, expected reason]
var invalid_templates = [
	["", REASON_EMPTY],
	['__coverage_hit("{path}")', REASON_NO_LINE],
	["{path}", REASON_NO_LINE],
	["__coverage_hit()", REASON_NO_LINE],
	["{LINE}", REASON_UNKNOWN % "{LINE}"],
	["{}", REASON_UNKNOWN % "{}"],
	["hit({line}, {first}, {second})", REASON_UNKNOWN % "{first}"],
	["__coverage_hit({column})", REASON_UNKNOWN % "{column}"],
]


func test_config_has_the_contract_defaults() -> void:
	var config = InstrumentationConfig.new()
	assert_true(config.enable_instrumentation)
	assert_false(config.include_non_executable)
	assert_true(config.emit_function_metadata)
	assert_eq(config.hit_recorder_expression, "")


func test_request_defaults_to_an_empty_request() -> void:
	var request = InstrumentationRequest.new()
	assert_eq(request.source, "")
	assert_eq(request.script_path, "")
	assert_not_null(request.config)


func test_error_line_defaults_to_not_applicable() -> void:
	var error = InstrumentationError.new(
		InstrumentationError.InstrumentationStatus.INVALID_SOURCE, SCRIPT_PATH, "reason"
	)
	assert_eq(error.original_line, -1)


func test_statuses_are_the_contract_statuses() -> void:
	assert_eq_deep(
		InstrumentationError.InstrumentationStatus.keys(),
		["UNSUPPORTED_SYNTAX", "INVALID_SOURCE", "INVALID_CONFIGURATION"]
	)


func test_contract_version_names_the_published_contract() -> void:
	var path = "res://docs/instrumentation-contract-v%s.md" % InstrumentationContract.VERSION
	assert_true(FileAccess.file_exists(path), path + " is missing")


func test_valid_template_passes(template = use_parameters(valid_templates)) -> void:
	assert_null(InstrumentationConfigValidator.validate(_request(template)))


func test_invalid_template_is_rejected(case = use_parameters(invalid_templates)) -> void:
	_assert_rejected(_request(case[0]), case[1])


func test_invalid_template_is_rejected_when_disabled(
	case = use_parameters(invalid_templates)
) -> void:
	var request = _request(case[0])
	request.config.enable_instrumentation = false
	_assert_rejected(request, case[1])


func test_null_config_is_rejected() -> void:
	var request = InstrumentationRequest.new()
	request.script_path = SCRIPT_PATH
	request.config = null
	_assert_rejected(request, "config is null")


func test_corpus_invalid_config_entry_matches_its_golden() -> void:
	var overrides = _json(INVALID_CONFIG_DIR + "/config.json")
	var golden = _json(INVALID_CONFIG_DIR + "/expected.error.json")
	var request = _request(overrides.get("hit_recorder_expression", ""))
	request.source = FileAccess.get_file_as_string(INVALID_CONFIG_DIR + "/source.gd")

	var error = InstrumentationConfigValidator.validate(request)
	assert_not_null(error)
	if error == null:
		return
	assert_eq(InstrumentationError.InstrumentationStatus.keys()[error.status], golden.status)
	assert_eq(error.original_line, int(golden.original_line))
	assert_eq(error.reason, golden.reason)


func _request(template: String) -> InstrumentationRequest:
	var request = InstrumentationRequest.new()
	request.script_path = SCRIPT_PATH
	request.config.hit_recorder_expression = template
	return request


func _assert_rejected(request: InstrumentationRequest, reason: String) -> void:
	var error = InstrumentationConfigValidator.validate(request)
	assert_not_null(error)
	if error == null:
		return
	assert_eq(error.status, InstrumentationError.InstrumentationStatus.INVALID_CONFIGURATION)
	assert_eq(error.original_line, -1)
	assert_eq(error.script_path, SCRIPT_PATH)
	assert_eq(error.reason, reason)


func _json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(parsed is Dictionary, path + " is not a JSON object")
	return parsed if parsed is Dictionary else {}
