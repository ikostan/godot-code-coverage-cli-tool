class_name InstrumentationConfigValidator
extends RefCounted
## Validates the configuration of an [InstrumentationRequest] (Contract §3.3).
##
## This runs before any source line is analysed, and also when instrumentation
## is disabled, so a configuration error always takes precedence over an error
## in the source (Contract §8).

const LINE_PLACEHOLDER := "{line}"
const KNOWN_PLACEHOLDERS: Array[String] = [LINE_PLACEHOLDER, "{path}"]
## A placeholder is any {…} with no braces inside.
const PLACEHOLDER_PATTERN := "\\{[^{}]*\\}"


## Returns null when the configuration is valid, otherwise the first failure in
## this order: null configuration, empty template, unknown placeholder, missing
## {line}.
static func validate(request: InstrumentationRequest) -> InstrumentationError:
	if request.config == null:
		return _error(request, "config is null")

	var template := request.config.hit_recorder_expression
	if template.is_empty():
		return _error(request, "hit_recorder_expression is empty")

	var unknown := _first_unknown_placeholder(template)
	if not unknown.is_empty():
		return _error(request, "unknown placeholder %s in hit_recorder_expression" % unknown)

	if not template.contains(LINE_PLACEHOLDER):
		return _error(request, "hit_recorder_expression must contain {line}")

	return null


# Returns the first unknown placeholder in template order, or "" if there is none.
static func _first_unknown_placeholder(template: String) -> String:
	var pattern := RegEx.create_from_string(PLACEHOLDER_PATTERN)
	for found in pattern.search_all(template):
		var placeholder := found.get_string()
		if not KNOWN_PLACEHOLDERS.has(placeholder):
			return placeholder
	return ""


static func _error(request: InstrumentationRequest, reason: String) -> InstrumentationError:
	return InstrumentationError.new(
		InstrumentationError.InstrumentationStatus.INVALID_CONFIGURATION,
		request.script_path,
		reason
	)
