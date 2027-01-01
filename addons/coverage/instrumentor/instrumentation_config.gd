class_name InstrumentationConfig
extends RefCounted
## Transformation configuration (Contract §3).
##
## The values below are the Contract §3 defaults, not the seed corpus defaults
## (Contract §13.3). [member hit_recorder_expression] has no usable default:
## left empty, it is rejected as INVALID_CONFIGURATION.

var enable_instrumentation: bool = true
var include_non_executable: bool = false
var emit_function_metadata: bool = true
var hit_recorder_expression: String = ""
