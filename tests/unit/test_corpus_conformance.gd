extends GutTest

# Corpus conformance of the Source Analyzer (#47): runs analyze() on every seed
# corpus entry. Sources are read as text, never loaded (tests/corpus/README.md).
#
# Only the classification-level fields of expected.metadata.json are compared.
# contract_version (#21) and hit_record_inserted (#20) belong to Epic #14.

const CorpusConfig = preload("res://tests/helpers/corpus_config.gd")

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

const FAILURE_ENTRIES = [
	"edge_cases_unsupported_syntax",
	"edge_cases_invalid_config",
]


func test_every_corpus_entry_is_covered() -> void:
	var expected: Array = SUCCESS_ENTRIES + FAILURE_ENTRIES
	expected.sort()
	var found = Array(DirAccess.get_directories_at(CORPUS_DIR))
	found.sort()
	assert_eq(found, expected)


func test_success_entry_matches_golden(entry = use_parameters(SUCCESS_ENTRIES)) -> void:
	var golden = _json(entry, "expected.metadata.json")
	var result = _analyze(entry)
	assert_true(result is AnalysisResult, _describe(entry, result))
	if not result is AnalysisResult:
		return

	var expected_classes: Array = []
	var mappings: Array = golden.get("line_mappings", [])
	assert_eq(mappings.size(), result.classifications.size(), entry + ": one mapping per line")
	for index in mappings.size():
		assert_eq(int(mappings[index].original_line), index + 1, entry + ": original_line")
		expected_classes.append(mappings[index].classification)

	assert_eq_deep(Array(result.classifications), expected_classes)
	assert_eq_deep(_as_json(result.executable_lines), golden.get("executable_lines"))
	assert_eq_deep(_as_json(result.skipped_lines), golden.get("skipped_lines"))
	assert_eq_deep(_as_json(_function_dicts(result.functions)), golden.get("functions"))


func test_failure_entry_matches_golden(entry = use_parameters(FAILURE_ENTRIES)) -> void:
	var golden = _json(entry, "expected.error.json")
	var error = _analyze(entry)
	assert_true(error is InstrumentationError, entry + ": expected an error")
	if not error is InstrumentationError:
		return
	var status: String = InstrumentationError.InstrumentationStatus.keys()[error.status]
	assert_eq(status, golden.get("status"), entry)
	assert_eq(error.original_line, int(golden.get("original_line")), entry)
	assert_eq(error.reason, golden.get("reason"), entry)
	assert_eq(error.script_path, _source_path(entry), entry)


func test_analysis_is_deterministic(entry = use_parameters(SUCCESS_ENTRIES)) -> void:
	var first = _analyze(entry)
	var second = _analyze(entry)
	assert_true(first is AnalysisResult and second is AnalysisResult, entry)
	if first is AnalysisResult and second is AnalysisResult:
		assert_eq_deep(_snapshot(first), _snapshot(second))


func test_config_keys_are_known(entry = use_parameters(SUCCESS_ENTRIES + FAILURE_ENTRIES)) -> void:
	var path = "%s/%s/config.json" % [CORPUS_DIR, entry]
	if FileAccess.file_exists(path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		assert_true(data is Dictionary, path + " is not a JSON object")
	var overrides = CorpusConfig.overrides_of("%s/%s" % [CORPUS_DIR, entry])
	assert_eq(CorpusConfig.unknown_keys(overrides), [], path)


func test_unknown_config_key_is_rejected() -> void:
	var overrides = {"enable_instrumentation": false, "enable_instrumentaton": false}
	assert_eq(CorpusConfig.unknown_keys(overrides), ["enable_instrumentaton"])
	assert_null(CorpusConfig.build(overrides))


func _source_path(entry: String) -> String:
	return "%s/%s/source.gd" % [CORPUS_DIR, entry]


func _json(entry: String, file_name: String) -> Dictionary:
	var path = "%s/%s/%s" % [CORPUS_DIR, entry, file_name]
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, path + " is not a JSON object")
	return data if data is Dictionary else {}


# An InstrumentationError or AnalysisResult, or null when config.json is invalid.
func _analyze(entry: String) -> RefCounted:
	var config = CorpusConfig.build(CorpusConfig.overrides_of("%s/%s" % [CORPUS_DIR, entry]))
	assert_not_null(config, entry + "/config.json has an unknown key")
	var request = InstrumentationRequest.new()
	request.source = FileAccess.get_file_as_string(_source_path(entry))
	assert_false(request.source.is_empty(), "cannot read " + _source_path(entry))
	request.script_path = _source_path(entry)
	request.config = config
	return InstrumentationSourceAnalyzer.analyze(request)


func _describe(entry: String, result) -> String:
	if result is InstrumentationError:
		return "%s: line %d: %s" % [entry, result.original_line, result.reason]
	return entry


# The value as it reads back from JSON, where every number is a float.
func _as_json(value):
	return JSON.parse_string(JSON.stringify(value))


func _function_dicts(functions: Array[FunctionMetadata]) -> Array:
	var rows: Array = []
	for function in functions:
		var row = {
			"name": function.name,
			"start_line": function.start_line,
			"end_line": function.end_line,
			"class_scope": function.class_scope,
			"is_static": function.is_static,
		}
		rows.append(row)
	return rows


# Every field of the result as plain values, so two results can be compared.
func _snapshot(result: AnalysisResult) -> Dictionary:
	var states: Array = []
	for state in result.line_states:
		var row = [state.original_line, state.code, state.statement_line]
		row.append(_scope_row(state.scope))
		row.append(_scope_row(state.opened_scope))
		states.append(row)
	return {
		"script_path": result.script_path,
		"source_lines": Array(result.source_lines),
		"classifications": Array(result.classifications),
		"line_states": states,
		"executable_lines": result.executable_lines,
		"skipped_lines": result.skipped_lines,
		"functions": _function_dicts(result.functions),
	}


func _scope_row(scope: InstrumentationBlockScope) -> Array:
	if scope == null:
		return []
	return [scope.kind, scope.name, Array(scope.class_names), scope.start_line, scope.end_line]
