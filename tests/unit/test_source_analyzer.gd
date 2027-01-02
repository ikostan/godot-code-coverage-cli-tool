extends GutTest

# The Source Analyzer entry point (#47): stage order, error precedence
# (Instrumentation Contract v1.7 §8) and the fields of AnalysisResult.

const SCRIPT_PATH = "res://analyzed.gd"
const TEMPLATE = "__coverage_hit({line})"

const UNSUPPORTED = InstrumentationError.InstrumentationStatus.UNSUPPORTED_SYNTAX
const INVALID_SOURCE = InstrumentationError.InstrumentationStatus.INVALID_SOURCE
const INVALID_CONFIG = InstrumentationError.InstrumentationStatus.INVALID_CONFIGURATION

const SOURCE = "extends Node\n\nfunc f():\n\tvar a = 1 + \\\n\t\t2\n\treturn a\n"


func test_result_holds_every_field() -> void:
	var result = _analyze(SOURCE)
	assert_true(result is AnalysisResult)
	if not result is AnalysisResult:
		return
	assert_eq(result.script_path, SCRIPT_PATH)
	assert_eq(result.source_lines.size(), 6)
	assert_eq(
		Array(result.classifications),
		["structural", "non_executable", "structural", "executable", "structural", "executable"]
	)
	assert_eq(result.executable_lines, [4, 6])
	assert_eq(result.skipped_lines, [1, 2, 3, 5])
	assert_eq(result.line_states.size(), 6)
	assert_false(result.line_states[0].scope.is_function_body(), "line 1 is top level")
	assert_true(result.line_states[3].scope.is_function_body(), "line 4 is in f")
	assert_true(result.line_states[4].is_continuation(), "line 5 continues line 4")
	assert_eq(result.functions.size(), 1)
	assert_eq(result.functions[0].name, "f")


func test_disabled_instrumentation_is_still_analyzed() -> void:
	var config = _config()
	config.enable_instrumentation = false
	var result = _analyze(SOURCE, config)
	assert_true(result is AnalysisResult)
	if result is AnalysisResult:
		assert_eq(result.executable_lines, [4, 6])


func test_disabled_function_metadata_gives_no_functions() -> void:
	var config = _config()
	config.emit_function_metadata = false
	var result = _analyze(SOURCE, config)
	assert_true(result is AnalysisResult)
	if result is AnalysisResult:
		assert_eq(result.functions.size(), 0)
		assert_eq(result.executable_lines, [4, 6])


func test_configuration_error_comes_before_source_errors() -> void:
	var config = _config()
	config.hit_recorder_expression = ""
	var error = _analyze("func f():\n\tvar a = [\n", config)
	_assert_error(error, INVALID_CONFIG, -1, "hit_recorder_expression is empty")


func test_null_request_is_refused() -> void:
	var error = InstrumentationSourceAnalyzer.analyze(null)
	assert_true(error is InstrumentationError, "expected an error: request is null")
	if not error is InstrumentationError:
		return
	assert_eq(error.status, INVALID_CONFIG)
	assert_eq(error.original_line, -1)
	assert_eq(error.reason, "request is null")
	assert_eq(error.script_path, "")


func test_null_config_is_refused() -> void:
	var request = InstrumentationRequest.new()
	request.source = SOURCE
	request.script_path = SCRIPT_PATH
	request.config = null
	var error = InstrumentationSourceAnalyzer.analyze(request)
	_assert_error(error, INVALID_CONFIG, -1, "config is null")


func test_block_tracker_error_wins_over_an_earlier_classification_error() -> void:
	# Line 2 is refused by the classifier, line 5 by the block tracker.
	var classifier_only = "func f(a):\n\tmatch a:\n\t\t1:\n\t\t\tpass\n"
	_assert_error(
		_analyze(classifier_only), UNSUPPORTED, 2, InstrumentationLineClassifier.REASON_MATCH
	)
	var both = classifier_only + "\tvar b = [\n"
	_assert_error(
		_analyze(both), UNSUPPORTED, 5, InstrumentationBlockTracker.REASON_BRACKET_CONTINUATION
	)


func test_invalid_source_is_returned_unchanged() -> void:
	var error = _analyze('func f():\n\tvar a = "open\n')
	_assert_error(error, INVALID_SOURCE, 2, InstrumentationBlockTracker.REASON_UNTERMINATED_STRING)


func test_request_is_not_changed() -> void:
	var config = _config()
	var request = _request(SOURCE, config)
	InstrumentationSourceAnalyzer.analyze(request)
	assert_eq(request.source, SOURCE)
	assert_eq(request.script_path, SCRIPT_PATH)
	assert_same(request.config, config)
	assert_eq(config.hit_recorder_expression, TEMPLATE)


func _config() -> InstrumentationConfig:
	var config = InstrumentationConfig.new()
	config.hit_recorder_expression = TEMPLATE
	return config


func _request(source: String, config: InstrumentationConfig) -> InstrumentationRequest:
	var request = InstrumentationRequest.new()
	request.source = source
	request.script_path = SCRIPT_PATH
	request.config = config
	return request


func _analyze(source: String, config: InstrumentationConfig = _config()) -> RefCounted:
	return InstrumentationSourceAnalyzer.analyze(_request(source, config))


func _assert_error(error, status: int, line: int, reason: String) -> void:
	assert_true(error is InstrumentationError, "expected an error: " + reason)
	if not error is InstrumentationError:
		return
	assert_eq(error.status, status, reason)
	assert_eq(error.original_line, line, reason)
	assert_eq(error.reason, reason)
	assert_eq(error.script_path, SCRIPT_PATH)
