class_name InstrumentationRequest
extends RefCounted
## Input of the instrumentor (Contract §2).

## Complete, unmodified original GDScript source.
var source: String = ""
## Stable identifier, used in metadata and reports.
var script_path: String = ""
## Explicit transformation configuration.
var config: InstrumentationConfig = InstrumentationConfig.new()
