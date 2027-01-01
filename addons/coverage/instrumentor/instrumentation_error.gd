class_name InstrumentationError
extends RefCounted
## A failed transformation (Contract §8). It never carries instrumented source.

enum InstrumentationStatus {
	UNSUPPORTED_SYNTAX,
	INVALID_SOURCE,
	INVALID_CONFIGURATION,
}

var status: InstrumentationStatus
var script_path: String
## Original 1-based line number, or -1 when not applicable.
var original_line: int
var reason: String


func _init(
	error_status: InstrumentationStatus,
	error_script_path: String,
	error_reason: String,
	error_line: int = -1
) -> void:
	status = error_status
	script_path = error_script_path
	reason = error_reason
	original_line = error_line
